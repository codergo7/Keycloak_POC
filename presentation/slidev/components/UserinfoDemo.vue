<script setup lang="ts">
// The nine steps of scripts/demo-userinfo.sh, one per click (backup slide b-userinfo-demo). Needs `clicks: 9`.
// Left: the steps, each with its result once it has run. Right: where the request goes (a packet travels
// and stops where the answer comes from), the command and the real response, what the step proves, and a
// table comparing what alice's access token says with what UserInfo says. Responses are the ones the
// script printed on the cluster.
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => Math.min(Math.max($clicks.value, 0), 9))

interface Step { t: string, code: string, cls: string, end: string, stop: string, gw: string, cmd: string, res: string, proves: string }
const steps: Step[] = [
  { t: 'Find the endpoint', code: '200', cls: 'ok', end: 'Keycloak', stop: 'discovery', gw: 'no token · passes',
    cmd: 'GET /realms/demo/.well-known/openid-configuration',
    res: '"userinfo_endpoint": "…/realms/demo/protocol/openid-connect/userinfo"',
    proves: 'The client finds UserInfo like the token and JWKS URLs.' },
  { t: 'alice asks who she is', code: '200', cls: 'ok', end: 'Keycloak', stop: 'userinfo', gw: 'jwt_authn ✓',
    cmd: 'GET /userinfo · Authorization: Bearer $TOKEN   (scope=openid)',
    res: '{"sub":"eb85…","preferred_username":"alice","name":"Alice Engineer","groups":["/engineering"],"realm_access":{…},…}',
    proves: 'The access token is the only credential. sub equals the ID token\'s sub: the client must check that.' },
  { t: 'Token vs UserInfo', code: 'diff', cls: 'info', end: 'Keycloak', stop: 'userinfo', gw: 'jwt_authn ✓',
    cmd: 'compare the keys of the access token and of the answer',
    res: 'only in the token: aud azp exp iat iss jti scope sid typ · in both: sub name email groups realm_access …',
    proves: 'UserInfo is not a token: no iss, aud or exp. Nobody should validate it as one.' },
  { t: 'Three wrong requests', code: '403 · 401 · 401', cls: 'bad', end: 'Keycloak', stop: '403 · 401', gw: 'broken token → 401 here',
    cmd: 'scope=profile (no openid) · no token · Bearer not.a.jwt',
    res: '403 insufficient_scope "Missing openid scope" · 401 Bearer realm="demo" · 401 "Jwt header is an invalid JSON" (istio-envoy)',
    proves: 'Keycloak wants the openid scope. A broken token never reaches it: the gateway answers.' },
  { t: 'A UserInfo-only claim', code: '200', cls: 'ok', end: 'Keycloak', stop: 'mapper: userinfo only', gw: 'jwt_authn ✓',
    cmd: 'add mapper to cli-client: support_tier=gold · Add to userinfo ✓ · access/ID token ✗',
    res: 'access token: support_tier absent · UserInfo: "support_tier": "gold"',
    proves: 'Each mapper picks its targets. Profile data can stay out of every token.' },
  { t: 'Admin changes her name', code: '200', cls: 'ok', end: 'Keycloak', stop: 'reads the user now', gw: 'jwt_authn ✓',
    cmd: 'PUT /admin/realms/demo/users/<alice> {"lastName":"Architect"} · same token → /userinfo',
    res: 'token: family_name "Engineer" · UserInfo: family_name "Architect"',
    proves: 'The token is a copy from login. UserInfo reads the user on every call.' },
  { t: 'Her session ends', code: '401 · 200', cls: 'mix', end: 'Keycloak · sidecar', stop: 'session gone · exp ok', gw: 'jwt_authn ✓',
    cmd: 'POST /admin/realms/demo/users/<alice>/logout · same token → /userinfo and /api/user',
    res: 'UserInfo 401 error="invalid_token" "user_session_not_found" · /api/user 200',
    proves: 'Only an online check sees a logout. The sidecar accepts the token until exp.' },
  { t: 'A service account', code: '200', cls: 'ok', end: 'Keycloak', stop: 'service-account user', gw: 'jwt_authn ✓',
    cmd: 'grant_type=client_credentials scope=openid → /userinfo',
    res: '{"sub":"82e4…","preferred_username":"service-account-cli-client"}',
    proves: 'A client token works too. The answer is about the client\'s service-account user.' },
  { t: 'A signed answer', code: '200 JWT', cls: 'info', end: 'Keycloak', stop: 'signs with realm key', gw: 'jwt_authn ✓',
    cmd: 'cli-client: user.info.response.signature.alg=RS256 → /userinfo',
    res: 'Content-Type: application/jwt · {"alg":"RS256","kid":"dTAU…"} · {"iss":"…/realms/demo","aud":"cli-client","sub":"eb85…"}',
    proves: 'A signed answer can be passed on and checked later, with the same JWKS as the tokens.' },
]
const cur = computed(() => (s.value >= 1 ? steps[s.value - 1] : null))

// what alice's access token says vs what UserInfo says, after each step
const rows = computed(() => {
  const n = s.value
  return [
    { k: 'family_name', t: 'Engineer', u: n === 6 ? 'Architect' : 'Engineer', hi: n === 6 },
    { k: 'support_tier', t: 'absent', u: n === 5 ? 'gold' : 'absent', hi: n === 5 },
    { k: 'session', t: 'not checked', u: n === 7 ? 'gone → 401' : 'alive', hi: n === 7 },
    { k: 'iss · aud · exp', t: 'yes', u: n === 9 ? 'iss · aud (signed)' : 'no', hi: n === 3 || n === 9 },
  ]
})
</script>

<template>
  <div class="ud">
    <!-- the steps -->
    <div class="list">
      <div v-for="(st, i) in steps" :key="st.t" class="it" :class="{ done: s > i + 1, now: s === i + 1 }">
        <span class="no mono">{{ i + 1 }}</span>
        <span class="tl">{{ st.t }}</span>
        <span class="code mono" :class="[st.cls, { on: s >= i + 1 }]">{{ st.code }}</span>
      </div>
    </div>

    <!-- intro -->
    <div class="intro" :class="{ on: s === 0 }">
      <p><b>make demo-userinfo</b> · nine steps, 13 checks against the running cluster, each with a <span class="why">Why:</span> line.</p>
      <p class="mono small">scripts/demo-userinfo.sh · AUTO=1 for no pauses · undoes its changes at the end</p>
    </div>

    <!-- the path -->
    <div class="path" :class="{ on: s >= 1 }">
      <div class="node mono" style="left: 0">client<small>{{ s === 8 ? 'cli-client (no user)' : 'cli-client · alice' }}</small></div>
      <div class="node mono gw" :class="{ stopped: s === 4 }" style="left: 190px">gateway<small>{{ cur?.gw }}</small></div>
      <div class="node mono end" :class="cur?.cls" style="left: 400px">{{ cur?.end }}<small>{{ cur?.stop }}</small></div>
      <div class="rail" />
      <div v-if="cur" :key="s" class="pkt" :class="cur.cls" />
    </div>

    <!-- terminal -->
    <Transition name="def" mode="out-in">
      <div v-if="cur" :key="s" class="term mono">
        <div class="cmd">$ {{ cur.cmd }}</div>
        <div class="res"><span class="code" :class="cur.cls">{{ cur.code }}</span> {{ cur.res }}</div>
        <div class="pv"><b>Why:</b> {{ cur.proves }}</div>
      </div>
    </Transition>

    <!-- token vs userinfo -->
    <div class="cmp" :class="{ on: s >= 2 }">
      <div class="ch mono"></div><div class="ch mono green">alice's access token</div><div class="ch mono violet">UserInfo says</div>
      <template v-for="r in rows" :key="r.k">
        <div class="ck mono">{{ r.k }}</div>
        <div class="cv">{{ r.t }}</div>
        <div class="cv u" :class="{ hi: r.hi }">{{ r.u }}</div>
      </template>
    </div>
  </div>
</template>

<style scoped>
.ud { --navy: #14213d; --blue: #2459c9; --orange: #c2570c; --red: #c0392b; --violet: #7b3fbf; --green: #1f8a5b; --amber: #b7791f; --muted: #7a8496;
  position: relative; width: 894px; height: 380px; margin-top: 0.8rem; }
.mono { font-family: 'JetBrains Mono', monospace; }
.ok { --c: var(--green); --cbg: #e7f5ee; }
.bad { --c: var(--red); --cbg: #fbe3e0; }
.info { --c: var(--violet); --cbg: #f3effa; }
.mix { --c: var(--orange); --cbg: #fbe9dc; }

/* steps */
.list { position: absolute; left: 0; top: 0; width: 262px; display: flex; flex-direction: column; gap: 4px; }
.it { display: flex; align-items: center; gap: 0.5rem; height: 36px; padding: 0 0.5rem; border-radius: 9px; background: #fff;
  border: 1px solid #e6eaf2; opacity: 0.45; transition: all 0.35s; }
.it.done { opacity: 0.85; }
.it.now { opacity: 1; border-color: var(--blue); box-shadow: 0 0 0 3px rgba(36, 89, 201, 0.15); }
.it .no { flex: none; width: 1.2rem; height: 1.2rem; border-radius: 50%; display: grid; place-items: center; font-size: 0.56rem; font-weight: 700;
  color: #fff; background: #b8c3d8; }
.it.now .no, .it.done .no { background: var(--blue); }
.tl { flex: 1; font-size: 0.66rem; color: var(--navy); }
.code { padding: 0.04rem 0.4rem; border-radius: 99px; background: var(--cbg); color: var(--c); font-weight: 700; font-size: 0.52rem; white-space: nowrap; }
.it .code { opacity: 0; transform: scale(0.7); transition: all 0.35s 0.9s; }
.it .code.on { opacity: 1; transform: none; }

/* intro */
.intro { position: absolute; left: 290px; top: 110px; width: 600px; opacity: 0; transition: opacity 0.4s; }
.intro.on { opacity: 1; }
.intro p { margin: 0 0 0.4rem !important; font-size: 0.9rem; color: #1b2433; }
.intro .small { font-size: 0.62rem; color: var(--muted); }
.why { color: #b5179e; font-weight: 700; }

/* path */
.path { position: absolute; left: 290px; top: 0; width: 600px; height: 70px; opacity: 0; transition: opacity 0.4s; }
.path.on { opacity: 1; }
.node { position: absolute; top: 8px; width: 196px; height: 50px; padding: 0.3rem 0.5rem; border-radius: 10px; background: #fff;
  border: 1.5px solid #c9d2e3; font-size: 0.68rem; font-weight: 700; color: var(--navy); z-index: 1; transition: all 0.35s; }
.node:first-child { width: 150px; }
.node.gw { width: 170px; }
.node.gw.stopped { border-color: var(--red); background: #fbe3e0; }
.node.gw.stopped small { color: var(--red); font-weight: 700; }
.node small { display: block; font-size: 0.48rem; font-weight: 400; color: var(--muted); }
.node.end { border-color: var(--c, #c9d2e3); background: var(--cbg, #fff); }
.node.end small { color: var(--c); font-weight: 700; }
.rail { position: absolute; left: 140px; right: 180px; top: 33px; height: 2px; background: #d5dcea; }
.pkt { position: absolute; top: 27px; left: 150px; width: 14px; height: 14px; border-radius: 50%; background: var(--c); z-index: 2;
  box-shadow: 0 0 0 4px color-mix(in srgb, var(--c) 25%, transparent); animation: go 0.9s ease-in-out forwards; }
@keyframes go { 0% { left: 150px; } 100% { left: 386px; } }

/* terminal */
.term { position: absolute; left: 290px; top: 80px; width: 604px; padding: 0.6rem 0.75rem; border-radius: 12px; background: #0f1a2e; color: #dfe6f3; }
.cmd { font-size: 0.58rem; color: #f3c969; white-space: pre-wrap; word-break: break-all; }
.res { margin-top: 0.45rem; font-size: 0.56rem; line-height: 1.45; color: #dfe6f3; word-break: break-word; }
.res .code { margin-right: 0.3rem; }
.pv { margin-top: 0.55rem; padding-top: 0.45rem; border-top: 1px solid #2a3a58; font: 400 0.66rem 'Inter', sans-serif; color: #f0b7e3; }
.pv b { color: #ff7ad9; }

/* token vs userinfo */
.cmp { position: absolute; left: 290px; top: 236px; width: 604px; display: grid; grid-template-columns: 7.5rem 1fr 1fr; gap: 3px 0.4rem;
  opacity: 0; transition: opacity 0.4s; }
.cmp.on { opacity: 1; }
.ch { font-size: 0.48rem; text-transform: uppercase; letter-spacing: 0.08em; font-weight: 700; }
.ch.green { color: var(--green); }
.ch.violet { color: var(--violet); }
.ck { font-size: 0.54rem; color: var(--muted); align-self: center; }
.cv { padding: 0.15rem 0.5rem; border-radius: 7px; border: 1.5px solid #e2e6ee; background: #fff; font-size: 0.6rem; color: var(--navy); transition: all 0.4s; }
.cv.u.hi { border-color: var(--violet); background: #f3effa; color: var(--violet); font-weight: 700; }

.def-enter-active, .def-leave-active { transition: opacity 0.25s; }
.def-enter-from, .def-leave-to { opacity: 0 !important; }
</style>
