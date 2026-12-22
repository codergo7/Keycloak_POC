<script setup lang="ts">
// The OpenID Connect UserInfo endpoint (backup slide b-userinfo). Needs `clicks: 6`.
// Left: the client and what it holds. Middle: the request to Keycloak. Right: what Keycloak does with it.
// Click 0: the client holds an ID token and an access token after login.
// Click 1: it finds userinfo_endpoint in discovery and sends GET with Bearer <access token>.
// Click 2: Keycloak's checks: signature and exp, the openid scope (else 403), a live session (else 401).
// Click 3: Keycloak loads the user now and runs every mapper with "Add to userinfo" → JSON answer.
// Click 4: optional: a signed answer (application/jwt) with iss and aud, per client.
// Click 5: ID token, access token and UserInfo side by side.
// Click 6: when to use it, and when not.
// Status codes and claims were measured on the cluster with scripts/demo-userinfo.sh; see doc/userinfo.md.
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => Math.min(Math.max($clicks.value, 0), 6))
const on = (n: number) => ({ on: s.value >= n, now: s.value === n })
const only = (...n: number[]) => ({ on: n.includes(s.value) })

const checks = [
  { k: 'signature + exp', d: 'realm key, not expired', fail: '401' },
  { k: 'scope has openid', d: 'it is an OIDC endpoint', fail: '403' },
  { k: 'session still alive', d: 'not logged out', fail: '401' },
]
const answer = [
  ['sub', '"eb85…"'], ['preferred_username', '"alice"'], ['name', '"Alice Engineer"'],
  ['email', '"alice@example.test"'], ['groups', '["/engineering"]'], ['realm_access', '{roles: […]}'],
]
const cards = [
  { k: 'ID token', who: 'the client', what: 'proof of the login', fresh: 'copy from login', check: 'client, offline', cls: 'blue' },
  { k: 'Access token', who: 'the APIs', what: 'aud, scope, roles', fresh: 'copy from login', check: 'sidecar, offline', cls: 'green' },
  { k: 'UserInfo', who: 'the client', what: 'profile claims', fresh: 'read now', check: 'Keycloak, online', cls: 'violet' },
]

const defs: Record<number, [string, string]> = {
  0: ['After login', 'the client holds two tokens. Both are copies of the user, made at login time.'],
  1: ['UserInfo request', 'GET (or POST) to userinfo_endpoint from discovery, with the access token as Bearer. No client secret.'],
  2: ['Checks', 'the same token checks as an API, plus two only Keycloak can do: the openid scope and a live session.'],
  3: ['Answer', 'claims of the user as they are now, from every mapper with "Add to userinfo" on. No iss, aud or exp: it is not a token.'],
  4: ['Signed answer', 'per client (user.info.response.signature.alg). A JWT with iss and aud=client, signed with the realm key.'],
  5: ['Three views', 'same user, three purposes. Only UserInfo is live, and only UserInfo needs Keycloak to be up.'],
  6: ['Rule of thumb', 'the client asks UserInfo for the profile. APIs check the access token, offline.'],
}
</script>

<template>
  <div class="ux">
    <svg class="wires" viewBox="0 0 894 250">
      <defs>
        <marker id="ux-a" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">
          <path d="M0,0 L10,5 L0,10 z" fill="context-stroke" />
        </marker>
      </defs>
      <path class="w req" :class="{ on: s >= 1 && s <= 4 }" d="M212,70 L470,70" marker-end="url(#ux-a)" />
      <path class="w res" :class="{ on: s >= 3 && s <= 4 }" d="M470,112 L214,112" marker-end="url(#ux-a)" />
    </svg>

    <!-- the client -->
    <div class="client">
      <div class="ct"><span class="i-carbon-application ic" /><div><b>Client</b><small>oauth2-proxy · cli-client</small></div></div>
      <div class="tok blue"><small class="mono">ID token</small>who logged in · for me</div>
      <div class="tok green"><small class="mono">access token</small>aud spring-api · for APIs</div>
      <div class="tok violet" :class="on(3)"><small class="mono">UserInfo answer</small>{{ s === 4 ? 'signed JWT' : 'JSON · current profile' }}</div>
    </div>

    <!-- labels on the wires -->
    <span class="lbl req" :class="{ on: s >= 1 && s <= 4 }" style="left: 222px; top: 46px">GET /protocol/openid-connect/userinfo</span>
    <span class="lbl req mono2" :class="{ on: s >= 1 && s <= 4 }" style="left: 222px; top: 76px">Authorization: Bearer &lt;access token&gt;</span>
    <span class="lbl res" :class="{ on: s >= 3 && s <= 4 }" style="left: 222px; top: 118px">{{ s === 4 ? '200 · application/jwt' : '200 · application/json' }}</span>
    <span class="lbl disc" :class="only(1)" style="left: 222px; top: 150px">URL from .well-known → userinfo_endpoint</span>

    <!-- Keycloak -->
    <div class="kc" :class="{ dim: s === 0 }">
      <div class="kt"><b>Keycloak</b><small class="mono">realm demo</small></div>
      <div class="sec mono" :class="on(2)">checks</div>
      <div v-for="c in checks" :key="c.k" class="chk" :class="on(2)">
        <span class="ok">✓</span><b>{{ c.k }}</b><small>{{ c.d }}</small><span class="fail mono">else {{ c.fail }}</span>
      </div>
      <div class="sec mono" :class="on(3)">then</div>
      <div class="chk" :class="on(3)"><span class="ok">↻</span><b>load the user now</b><small>database / LDAP</small></div>
      <div class="chk" :class="on(3)"><span class="ok">⚙</span><b>mappers with “Add to userinfo”</b></div>
    </div>

    <!-- the answer -->
    <div class="ans mono" :class="only(3, 4)">
      <template v-if="s !== 4">
        <div class="at">{</div>
        <div v-for="a in answer" :key="a[0]" class="ar"><span class="k">"{{ a[0] }}"</span>: {{ a[1] }},</div>
        <div class="at">}<span class="miss">no iss · aud · exp</span></div>
      </template>
      <template v-else>
        <div class="ar"><span class="k">header</span> {"alg":"RS256","kid":"…"}</div>
        <div class="ar"><span class="k">payload</span> {"iss":"…/realms/demo",</div>
        <div class="ar">&nbsp;"aud":"cli-client","sub":"eb85…",</div>
        <div class="ar">&nbsp;"preferred_username":"alice", …}</div>
        <div class="ar"><span class="k">signature</span> realm key, same JWKS</div>
      </template>
    </div>

    <!-- three views -->
    <div class="cards" :class="{ on: s >= 5 }">
      <div v-for="c in cards" :key="c.k" class="card3" :class="c.cls">
        <b>{{ c.k }}</b>
        <div><small>for</small>{{ c.who }}</div>
        <div><small>holds</small>{{ c.what }}</div>
        <div><small>data</small>{{ c.fresh }}</div>
        <div><small>checked by</small>{{ c.check }}</div>
      </div>
    </div>

    <!-- rules -->
    <div class="rules" :class="only(6)">
      <div class="rt mono">when to call UserInfo</div>
      <div class="do">✓ client needs profile data that isn't in its tokens</div>
      <div class="do">✓ client wants the current value, or to know the session is alive</div>
      <div class="do">✓ check that sub equals the ID token's sub</div>
      <div class="dont">✕ not for authorizing every API call: a network call to Keycloak each time</div>
    </div>

    <Transition name="def" mode="out-in">
      <div v-if="defs[s]" :key="s" class="def"><b class="mono">{{ defs[s][0] }}</b>{{ defs[s][1] }}</div>
    </Transition>
  </div>
</template>

<style scoped>
.ux { --navy: #14213d; --blue: #2459c9; --orange: #c2570c; --red: #c0392b; --violet: #7b3fbf; --green: #1f8a5b; --muted: #7a8496;
  position: relative; width: 894px; height: 380px; margin-top: 0.8rem; }
.mono { font-family: 'JetBrains Mono', monospace; }
.wires { position: absolute; left: 0; top: 0; width: 894px; height: 250px; pointer-events: none; }
.w { fill: none; stroke-width: 2; opacity: 0; transition: opacity 0.4s; }
.w.on { opacity: 1; }
.w.req { stroke: var(--violet); }
.w.res { stroke: var(--green); }

/* client */
.client { position: absolute; left: 0; top: 0; width: 210px; display: flex; flex-direction: column; gap: 6px; }
.ct { display: flex; align-items: center; gap: 0.5rem; padding: 0.4rem 0.55rem; border-radius: 10px; background: #fff; border: 1.5px solid #c9d2e3; }
.ct b { display: block; font-size: 0.74rem; color: var(--navy); }
.ct small, .kt small { font-size: 0.5rem; color: var(--muted); }
.ic { font-size: 1.2rem; color: var(--navy); }
.tok { padding: 0.3rem 0.55rem; border-radius: 9px; border: 1.5px solid var(--c); background: var(--cbg); font-size: 0.6rem; color: var(--navy); transition: all 0.4s; }
.tok small { display: block; font-size: 0.48rem; font-weight: 700; color: var(--c); }
.tok.violet { opacity: 0.25; border-style: dashed; }
.tok.violet.on { opacity: 1; border-style: solid; }
.blue { --c: var(--blue); --cbg: #eaf0fb; }
.green { --c: var(--green); --cbg: #e7f5ee; }
.violet { --c: var(--violet); --cbg: #f3effa; }

/* labels */
.lbl { position: absolute; font-size: 0.56rem; font-weight: 600; opacity: 0; transition: opacity 0.4s; white-space: nowrap; }
.lbl.on { opacity: 1; }
.lbl.req { color: var(--violet); }
.lbl.mono2 { font-family: 'JetBrains Mono', monospace; font-size: 0.5rem; }
.lbl.res { color: var(--green); }
.lbl.disc { color: var(--muted); font-style: italic; }

/* Keycloak */
.kc { position: absolute; left: 476px; top: 0; width: 418px; padding: 0.45rem 0.7rem 0.5rem; border-radius: 12px; background: #fff;
  border: 1.5px solid var(--orange); transition: opacity 0.4s; }
.kc.dim { opacity: 0.45; }
.kt { display: flex; align-items: baseline; gap: 0.5rem; margin-bottom: 0.2rem; }
.kt b { font-size: 0.78rem; color: var(--orange); }
.sec { font-size: 0.46rem; text-transform: uppercase; letter-spacing: 0.08em; color: var(--muted); margin-top: 0.25rem; opacity: 0.3; transition: opacity 0.4s; }
.sec.on { opacity: 1; }
.chk { display: flex; align-items: center; gap: 0.45rem; height: 22px; font-size: 0.6rem; color: var(--navy); opacity: 0.2; transition: opacity 0.4s; }
.chk.on { opacity: 1; }
.chk .ok { width: 1rem; text-align: center; color: var(--green); font-weight: 700; }
.chk small { color: var(--muted); font-size: 0.5rem; }
.chk .fail { margin-left: auto; font-size: 0.5rem; font-weight: 700; color: var(--red); background: #fbe3e0; padding: 0.02rem 0.35rem; border-radius: 99px; }

/* answer */
.ans { position: absolute; left: 0; top: 196px; width: 466px; padding: 0.45rem 0.7rem; border-radius: 12px; background: #0f1a2e; color: #dfe6f3;
  font-size: 0.56rem; line-height: 1.5; opacity: 0; transition: opacity 0.4s; }
.ans.on { opacity: 1; }
.ans .k { color: #c9a7f5; }
.ans .miss { margin-left: 0.8rem; color: #f3c969; }

/* cards */
.cards { position: absolute; left: 0; top: 196px; width: 894px; display: grid; grid-template-columns: repeat(3, 1fr); gap: 0.6rem;
  opacity: 0; transition: opacity 0.4s; }
.cards.on { opacity: 1; }
.card3 { padding: 0.4rem 0.65rem; border-radius: 10px; border: 1.5px solid var(--c); background: var(--cbg); font-size: 0.6rem; color: var(--navy); }
.card3 b { display: block; color: var(--c); font-size: 0.72rem; margin-bottom: 0.15rem; }
.card3 small { display: inline-block; width: 4.6rem; color: var(--muted); font-size: 0.5rem; }

/* rules */
.rules { position: absolute; left: 476px; top: 0; width: 418px; height: 186px; padding: 0.55rem 0.75rem; border-radius: 12px; background: #fff;
  border: 1.5px solid var(--navy); display: flex; flex-direction: column; justify-content: center; gap: 0.35rem; font-size: 0.7rem;
  opacity: 0; transition: opacity 0.4s; z-index: 2; }
.rules.on { opacity: 1; }
.rules .rt { font-size: 0.5rem; text-transform: uppercase; letter-spacing: 0.08em; color: var(--muted); margin-bottom: 0.2rem; }
.rules .do { color: var(--green); }
.rules .dont { color: var(--red); }

/* definition */
.def { position: absolute; left: 0; top: 318px; width: 894px; padding: 0.45rem 0.75rem; border-radius: 10px; background: #f4f6fb;
  font-size: 0.66rem; color: #1b2433; }
.def b { margin-right: 0.5rem; color: var(--violet); }
.def-enter-active, .def-leave-active { transition: opacity 0.25s; }
.def-enter-from, .def-leave-to { opacity: 0 !important; }
</style>
