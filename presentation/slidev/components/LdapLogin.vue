<script setup lang="ts">
// What Keycloak does when carol logs in (backup slide b-ldap-login). Needs `clicks: 7`.
// A sequence diagram: client, Keycloak, the corp directory, the Spring sidecar. The LDAP
// messages are the ones slapd logged for one real login (scripts/demo-ldap.sh, step 4).
// Click 1: the password grant reaches Keycloak; carol is not a local user.
// Click 2: bind as Keycloak's account.   Click 3: search carol.   Click 4: bind as carol.
// Click 5: search her groups.   Click 6: the mappers, and the linked copy in Keycloak.
// Click 7: the token, and Istio enforcing it like any other.
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => Math.min(Math.max($clicks.value, 0), 7))

const X = { cl: 70, kc: 300, ld: 580, sc: 824 }
type Lane = keyof typeof X
interface Msg { c: number, from: Lane, to: Lane, t: string, cls?: string }
const msgs: Msg[] = [
  { c: 1, from: 'cl', to: 'kc', t: 'POST /token  username=carol  password=•••••' },
  { c: 2, from: 'kc', to: 'ld', t: 'BIND cn=keycloak,ou=services,…', cls: 'svc' },
  { c: 2, from: 'ld', to: 'kc', t: '✓', cls: 'ret' },
  { c: 3, from: 'kc', to: 'ld', t: 'SEARCH ou=people  (uid=carol)', cls: 'svc' },
  { c: 3, from: 'ld', to: 'kc', t: 'uid=carol,ou=people,… · mail · entryUUID', cls: 'ret' },
  { c: 4, from: 'kc', to: 'ld', t: 'BIND uid=carol,ou=people,…  + her password', cls: 'pw' },
  { c: 4, from: 'ld', to: 'kc', t: '✓   (wrong password: 49 → 400 invalid_grant)', cls: 'ret pwr' },
  { c: 5, from: 'kc', to: 'ld', t: 'SEARCH ou=groups  (member=uid=carol,…)', cls: 'svc' },
  { c: 5, from: 'ld', to: 'kc', t: 'cn=engineering', cls: 'ret' },
  { c: 7, from: 'kc', to: 'cl', t: 'access token · groups /engineering · roles developer, user', cls: 'tok' },
  { c: 7, from: 'cl', to: 'sc', t: 'GET /api/user → 200   ·   /api/admin → 403', cls: 'api' },
]
const ROW0 = 62
const ROW = 20
const rowY = (i: number) => ROW0 + i * ROW + (i >= 9 ? 76 : 0)
const line = (m: Msg, i: number) => {
  const a = X[m.from], b = X[m.to], y = rowY(i)
  const d = b > a ? -6 : 6
  return { x1: a, x2: b + d, y }
}
const lbl = (m: Msg, i: number) => {
  const a = X[m.from], b = X[m.to]
  return { left: Math.min(a, b) + 8 + 'px', top: rowY(i) - 13 + 'px' }
}

const defs: Record<number, [string, string]> = {
  0: ['Federation', 'carol exists only in LDAP. Keycloak still issues her token, so the rest of the POC sees no difference.'],
  1: ['Providers', 'not a local user, so Keycloak asks its LDAP providers in priority order: corp-ldap (10), team-ldap (20).'],
  2: ['Bind account', 'Keycloak connects as cn=keycloak: it can read users and groups, but not passwords.'],
  3: ['Lookup', 'first login: by uid. Later logins: by entryUUID, the link Keycloak stored on its copy of carol.'],
  4: ['Password check', 'Keycloak binds as carol with the password she typed. LDAP says yes or no; Keycloak never sees a hash.'],
  5: ['Group mapper', 'groups are found by member=<her DN> (LOAD_GROUPS_BY_MEMBER_ATTRIBUTE).'],
  6: ['Import', 'Keycloak keeps a linked copy (federationLink, LDAP_ENTRY_DN) for sessions and roles, never the password.'],
  7: ['Same token', 'signed by Keycloak, checked by Istio: the mesh needed no change for LDAP users.'],
}
</script>

<template>
  <div class="ll">
    <!-- lanes -->
    <div class="lane cl" :style="{ left: X.cl - 60 + 'px' }"><b>Client</b><small>curl · browser</small></div>
    <div class="lane kc" :style="{ left: X.kc - 70 + 'px' }"><b>Keycloak</b><small>realm demo</small></div>
    <div class="lane ld" :style="{ left: X.ld - 70 + 'px' }"><b>corp LDAP</b><small>dc=corp,dc=example</small></div>
    <div class="lane sc" :style="{ left: X.sc - 70 + 'px' }"><b>Spring sidecar</b><small>jwt_authn · rbac</small></div>

    <svg class="wires" viewBox="0 0 894 350" style="height: 350px">
      <defs>
        <marker id="ll-a" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto">
          <path d="M0,0 L10,5 L0,10 z" fill="context-stroke" />
        </marker>
      </defs>
      <line v-for="x in X" :key="x" :x1="x" :x2="x" y1="44" y2="346" class="life" />
      <template v-for="(m, i) in msgs" :key="i">
        <line v-bind="{ x1: line(m, i).x1, x2: line(m, i).x2, y1: line(m, i).y, y2: line(m, i).y }"
              class="msg" :class="[m.cls, { on: s >= m.c, now: s === m.c }]" marker-end="url(#ll-a)" />
      </template>
    </svg>
    <span v-for="(m, i) in msgs" :key="'l' + i" class="lbl mono" :class="[m.cls, { on: s >= m.c, now: s === m.c }]" :style="lbl(m, i)">{{ m.t }}</span>

    <!-- mappers -->
    <div class="map" :class="{ on: s >= 6, now: s === 6 }">
      <div class="mt mono">mappers → Keycloak user carol</div>
      <div class="mr mono">uid → username · mail → email · cn, sn → names</div>
      <div class="mr mono"><b>engineering</b> → group /engineering → role <b>developer</b> · hardcoded → role <b>user</b></div>
      <div class="mr mono dim">stored: federationLink=corp-ldap · LDAP_ENTRY_DN · no password</div>
    </div>

    <Transition name="def" mode="out-in">
      <div v-if="defs[s]" :key="s" class="def"><b class="mono">{{ defs[s][0] }}</b>{{ defs[s][1] }}</div>
    </Transition>
  </div>
</template>

<style scoped>
.ll { --navy: #14213d; --blue: #2459c9; --orange: #c2570c; --red: #c0392b; --violet: #7b3fbf; --green: #1f8a5b; --teal: #0e7c86; --muted: #7a8496;
  position: relative; width: 894px; height: 380px; margin-top: 0.8rem; }
.mono { font-family: 'JetBrains Mono', monospace; }
.lane { position: absolute; top: 0; width: 140px; height: 40px; border-radius: 10px; background: #fff; border: 1.5px solid #c9d2e3;
  display: flex; flex-direction: column; align-items: center; justify-content: center; }
.lane.cl { width: 120px; }
.lane b { font-size: 0.7rem; color: var(--navy); }
.lane small { font: 0.46rem 'JetBrains Mono', monospace; color: var(--muted); }
.lane.kc { border-color: var(--navy); } .lane.ld { border-color: var(--blue); background: #eef3fd; }

.wires { position: absolute; inset: 0; width: 894px; height: 330px; overflow: visible; pointer-events: none; }
.life { stroke: #d5dcea; stroke-width: 1.5; stroke-dasharray: 3 4; }
.msg { stroke: var(--navy); stroke-width: 1.8; opacity: 0; transition: opacity 0.35s; }
.msg.on { opacity: 0.55; } .msg.now { opacity: 1; }
.msg.svc { stroke: var(--teal); } .msg.ret { stroke: var(--green); stroke-dasharray: 4 3; }
.msg.pw { stroke: var(--orange); stroke-width: 2.4; } .msg.tok { stroke: var(--violet); } .msg.api { stroke: var(--blue); }

.lbl { position: absolute; font-size: 0.5rem; font-weight: 600; color: var(--navy); white-space: nowrap; opacity: 0; transition: opacity 0.35s 0.15s; }
.lbl.on { opacity: 0.55; } .lbl.now { opacity: 1; }
.lbl.svc { color: var(--teal); } .lbl.ret { color: var(--green); } .lbl.pw { color: var(--orange); font-weight: 800; }
.lbl.pwr { color: var(--green); } .lbl.tok { color: var(--violet); } .lbl.api { color: var(--blue); }


.map { position: absolute; left: 150px; top: 228px; width: 530px; padding: 0.3rem 0.6rem; border-radius: 10px; background: #f3effa;
  border-left: 4px solid var(--violet); opacity: 0; transform: translateY(6px); transition: all 0.4s; }
.map.on { opacity: 0.75; transform: none; } .map.now { opacity: 1; box-shadow: 0 0 0 3px rgba(123, 63, 191, 0.15); }
.mt { font-size: 0.46rem; text-transform: uppercase; letter-spacing: 0.08em; color: var(--violet); }
.mr { font-size: 0.5rem; line-height: 1.5; color: #1b2433; }
.mr b { color: var(--violet); } .mr.dim { color: var(--muted); }

.ll > .def { position: absolute; left: 0; top: 362px; max-width: 894px; display: flex; align-items: baseline; gap: 0.5rem;
  font-size: 0.66rem; color: #1b2433; white-space: nowrap; }
.def b { font-size: 0.6rem; color: var(--blue); text-transform: uppercase; letter-spacing: 0.05em; }
.def-enter-active, .def-leave-active { transition: opacity 0.25s; }
.def-enter-from, .def-leave-to { opacity: 0 !important; }
</style>
