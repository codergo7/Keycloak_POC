<script setup lang="ts">
// The nine steps of scripts/demo-dcr.sh, one per click (backup slide b-dcr-demo). Needs `clicks: 9`.
// Left: the steps, each with its HTTP status once it has run. Right: where the request goes (a packet
// travels and stops where the answer comes from), the command and the real response, what the step
// proves, and what the app holds after it (initial access token, client credentials, registration
// access token, access token). Responses are the ones the script printed on the cluster.
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => Math.min(Math.max($clicks.value, 0), 9))

type Hop = 'app' | 'admin' | 'gw' | 'kc' | 'api'
interface Step {
  t: string, code: string, cls: string, from: Hop, to: Hop, stop: string,
  cmd: string, res: string, proves: string
}
const steps: Step[] = [
  { t: 'Find the endpoint', code: '200', cls: 'ok', from: 'app', to: 'kc', stop: 'discovery',
    cmd: 'GET /realms/demo/.well-known/openid-configuration',
    res: '"registration_endpoint": ".../clients-registrations/openid-connect"',
    proves: 'A client finds the endpoint the same way it finds the token endpoint.' },
  { t: 'Register, no token', code: '403', cls: 'bad', from: 'app', to: 'kc', stop: 'Trusted Hosts',
    cmd: 'POST /clients-registrations/openid-connect  {"client_name":"anon"}',
    res: 'Policy \'Trusted Hosts\' rejected request … Host not trusted.',
    proves: 'Anonymous registration is closed: no trusted hosts are configured.' },
  { t: 'Admin creates an IAT', code: 'IAT', cls: 'info', from: 'admin', to: 'kc', stop: 'admin API',
    cmd: 'POST /admin/realms/demo/clients-initial-access  {"count":1,"expiration":300}',
    res: 'alg=HS512  typ=InitialAccessToken  iss=…/realms/demo',
    proves: 'HMAC-signed: Istio can\'t verify it, so jwt_authn is off on this one route. Keycloak checks it.' },
  { t: 'Register with the IAT', code: '201', cls: 'ok', from: 'app', to: 'kc', stop: 'client created',
    cmd: 'POST … Bearer $IAT  {"client_name":"partner-batch","grant_types":["client_credentials"]}',
    res: 'client_id, client_secret, registration_access_token, registration_client_uri',
    proves: 'The app created its own client and got its own credentials.' },
  { t: 'Same IAT again', code: '401', cls: 'warn', from: 'app', to: 'kc', stop: 'IAT spent',
    cmd: 'POST … Bearer $IAT  {"client_name":"second"}',
    res: '"invalid_token": "No remaining count on initial access token"',
    proves: 'count 1 means one client. The ticket is spent.' },
  { t: 'Ask for scope reports', code: '403', cls: 'bad', from: 'app', to: 'kc', stop: 'Allowed Client Scopes',
    cmd: 'POST … Bearer $IAT2  {"client_name":"greedy","scope":"reports"}',
    res: 'Policy \'Allowed Client Scopes\' rejected request …',
    proves: 'Policies limit what a client may ask for: only the realm\'s default scopes.' },
  { t: 'Token, then the API', code: '200 · 403', cls: 'mix', from: 'app', to: 'api', stop: 'rbac: role user missing',
    cmd: 'client_credentials → GET api.localhost/api/public · /api/user',
    res: 'aud=spring-api · roles: default only → 200 /api/public · 403 RBAC: access denied',
    proves: 'Registered is not authorized: the sidecar still checks the roles.' },
  { t: 'Manage its own client', code: '200 · 204', cls: 'ok', from: 'app', to: 'kc', stop: 'RFC 7592',
    cmd: 'GET · PUT {"client_name":"partner-batch v2"} · DELETE  registration_client_uri',
    res: '200 · 200 (new RAT, old one → 401) · 204',
    proves: 'No admin after registration: the registration access token covers it.' },
  { t: 'Software statement', code: '400', cls: 'bad', from: 'app', to: 'kc', stop: 'JSON parse',
    cmd: 'POST … Bearer $IAT3  {"software_statement":"eyJ…"}',
    res: 'Unrecognized field "software_statement"',
    proves: 'Keycloak 26.7 doesn\'t support it, so a service in front has to verify it.' },
]
const cur = computed(() => (s.value >= 1 ? steps[s.value - 1] : null))

// what the app holds after each step
const wallet = computed(() => {
  const n = s.value
  return [
    { k: 'initial access token', v: n < 3 ? '—' : n === 3 ? '1 use left' : 'spent', st: n < 3 ? 'off' : n === 3 ? 'good' : 'spent' },
    { k: 'client_id + secret', v: n < 4 ? '—' : n < 8 ? 'partner-batch' : 'deleted', st: n < 4 ? 'off' : n < 8 ? 'good' : 'spent' },
    { k: 'registration access token', v: n < 4 ? '—' : n < 8 ? 'v1' : 'rotated, then deleted', st: n < 4 ? 'off' : n < 8 ? 'good' : 'spent' },
    { k: 'access token', v: n < 7 ? '—' : n === 7 ? 'aud spring-api · no roles' : 'valid until exp (5 min)', st: n < 7 ? 'off' : 'good' },
  ]
})

// path nodes: x positions in the strip
const X: Record<Hop, number> = { admin: 0, app: 0, gw: 190, kc: 400, api: 400 }
const gwText = computed(() => ({ 1: 'no token · nothing to check', 3: 'jwt_authn ✓ master realm token', 7: 'jwt_authn ✓ · rbac ✓' } as Record<number, string>)[s.value]
  ?? 'jwt_authn off on this route')
</script>

<template>
  <div class="dd">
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
      <p><b>make demo-dcr</b> · nine checks against the running cluster, each with a <span class="why">Why:</span> line.</p>
      <p class="mono small">scripts/demo-dcr.sh · AUTO=1 for no pauses · cleans up after itself</p>
    </div>

    <!-- the path -->
    <div class="path" :class="{ on: s >= 1 }">
      <div class="node mono" :style="{ left: X.app + 'px' }">{{ cur?.from === 'admin' ? 'admin' : 'app' }}<small>{{ cur?.from === 'admin' ? 'master realm token' : 'partner-batch' }}</small></div>
      <div class="node mono gw" :style="{ left: X.gw + 'px' }">gateway<small>{{ gwText }}</small></div>
      <div class="node mono end" :class="cur?.cls" :style="{ left: X.kc + 'px' }">
        {{ cur?.to === 'api' ? 'Spring sidecar' : 'Keycloak' }}<small>{{ cur?.stop }}</small>
      </div>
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

    <!-- what the app holds -->
    <div class="wallet" :class="{ on: s >= 1 }">
      <div class="wt mono">the app holds</div>
      <div v-for="w in wallet" :key="w.k" class="wi" :class="w.st">
        <small class="mono">{{ w.k }}</small><b>{{ w.v }}</b>
      </div>
    </div>
  </div>
</template>

<style scoped>
.dd { --navy: #14213d; --blue: #2459c9; --orange: #c2570c; --red: #c0392b; --violet: #7b3fbf; --green: #1f8a5b; --amber: #b7791f; --muted: #7a8496;
  position: relative; width: 894px; height: 380px; margin-top: 0.8rem; }
.mono { font-family: 'JetBrains Mono', monospace; }
.ok { --c: var(--green); --cbg: #e7f5ee; }
.bad { --c: var(--red); --cbg: #fbe3e0; }
.warn { --c: var(--amber); --cbg: #fdf3dc; }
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
.node small { display: block; font-size: 0.48rem; font-weight: 400; color: var(--muted); }
.node.end { border-color: var(--c, #c9d2e3); background: var(--cbg, #fff); }
.node.end small { color: var(--c); font-weight: 700; }
.rail { position: absolute; left: 140px; right: 180px; top: 33px; height: 2px; background: #d5dcea; }
.pkt { position: absolute; top: 27px; left: 150px; width: 14px; height: 14px; border-radius: 50%; background: var(--c); z-index: 2;
  box-shadow: 0 0 0 4px color-mix(in srgb, var(--c) 25%, transparent); animation: go 0.9s ease-in-out forwards; }
@keyframes go { 0% { left: 150px; } 100% { left: 386px; } }

/* terminal */
.term { position: absolute; left: 290px; top: 86px; width: 604px; padding: 0.6rem 0.75rem; border-radius: 12px; background: #0f1a2e; color: #dfe6f3; }
.cmd { font-size: 0.58rem; color: #f3c969; white-space: pre-wrap; word-break: break-all; }
.res { margin-top: 0.45rem; font-size: 0.58rem; line-height: 1.45; color: #dfe6f3; }
.res .code { margin-right: 0.3rem; }
.pv { margin-top: 0.55rem; padding-top: 0.45rem; border-top: 1px solid #2a3a58; font: 400 0.66rem 'Inter', sans-serif; color: #f0b7e3; }
.pv b { color: #ff7ad9; }

/* wallet */
.wallet { position: absolute; left: 290px; top: 222px; width: 604px; display: grid; grid-template-columns: auto repeat(4, 1fr); gap: 0.35rem;
  align-items: stretch; opacity: 0; transition: opacity 0.4s; }
.wallet.on { opacity: 1; }
.wt { align-self: center; font-size: 0.46rem; text-transform: uppercase; letter-spacing: 0.08em; color: var(--muted); width: 3.2rem; line-height: 1.3; }
.wi { padding: 0.3rem 0.45rem; border-radius: 9px; border: 1.5px solid #e2e6ee; background: #fff; transition: all 0.4s; }
.wi small { display: block; font-size: 0.44rem; color: var(--muted); }
.wi b { font-size: 0.6rem; color: var(--navy); }
.wi.off { opacity: 0.4; }
.wi.good { border-color: var(--green); background: #e7f5ee; }
.wi.good b { color: var(--green); }
.wi.spent { border-style: dashed; }
.wi.spent b { color: var(--muted); text-decoration: line-through; }

.def-enter-active, .def-leave-active { transition: opacity 0.25s; }
.def-enter-from, .def-leave-to { opacity: 0 !important; }
</style>
