<script setup lang="ts">
// The nine steps of scripts/demo-ldap.sh, one per click (backup slide b-ldap-demo). Needs `clicks: 9`.
// Left: the steps, each with its result once it has run. Right: who talks to whom (a packet
// travels and stops where the answer comes from), the command and the real output, the Why
// line, and for the login steps the user as the token shows it. Outputs are from the cluster.
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => Math.min(Math.max($clicks.value, 0), 9))

interface Card { user: string, dir: string, groups: string, roles: string }
interface Step {
  t: string, code: string, cls: string, path: [string, string, string], stop: string,
  cmd: string, res: string, why: string, card?: Card
}
const steps: Step[] = [
  { t: 'What Keycloak may read', code: 'read', cls: 'ok', path: ['cn=keycloak', 'ldapsearch', 'corp-ldap'], stop: 'ACL: read',
    cmd: 'ldapsearch -D cn=keycloak,ou=services,dc=corp,dc=example -b ou=people (uid=carol) \'*\'',
    res: 'uid: carol · cn: Carol Corp · mail: carol@corp.example · (no userPassword)',
    why: 'Keycloak reads with its own bind account, which can see users and groups but no passwords.' },
  { t: 'Search without login', code: '32', cls: 'bad', path: ['anonymous', 'ldapsearch', 'corp-ldap'], stop: 'ACL: nothing',
    cmd: 'ldapsearch -x -b dc=corp,dc=example \'(uid=*)\'',
    res: 'No such object (32)',
    why: 'A directory that answers anonymous searches leaks every name and email in the company.' },
  { t: 'carol logs in', code: '200 · 403', cls: 'mix', path: ['client', 'Keycloak', 'corp-ldap'], stop: 'bind as carol ✓',
    cmd: 'POST /realms/demo/protocol/openid-connect/token  username=carol password=carol',
    res: '200 · /api/user 200 · /api/admin 403 · wrong password → 400 invalid_grant',
    why: 'The token looks like any other token, so the mesh needs no change for LDAP users.',
    card: { user: 'carol', dir: 'corp-ldap (outside)', groups: '/engineering', roles: 'developer, user' } },
  { t: 'What LDAP saw', code: 'bind', cls: 'info', path: ['Keycloak', 'LDAP log', 'corp-ldap'], stop: 'slapd stats',
    cmd: 'docker logs corp-ldap | grep -E \'BIND|SRCH\'',
    res: 'BIND cn=keycloak → SRCH (uid=carol) → BIND uid=carol,ou=people,… → SRCH (member=uid=carol,…)',
    why: 'Keycloak never reads a password: it binds as the user, and LDAP says yes or no.' },
  { t: 'Keycloak’s copy', code: 'linked', cls: 'info', path: ['admin', 'admin API', 'Keycloak'], stop: 'user carol',
    cmd: 'GET /admin/realms/demo/users?username=carol · …/credentials',
    res: 'federationLink: corp-ldap · LDAP_ENTRY_DN: uid=carol,ou=people,… · password → corp-ldap',
    why: 'With import on, Keycloak keeps a linked copy for sessions and roles, never the password.' },
  { t: 'The inside directory', code: '200', cls: 'ok', path: ['client', 'Keycloak', 'team-ldap'], stop: 'mTLS · in the mesh',
    cmd: 'get-token.sh erin erin · get-token.sh frank frank',
    res: 'erin: groups /engineering → developer · frank: no group → user only, /api/user 200',
    why: 'A second provider is a second source of users; Keycloak asks them in priority order.',
    card: { user: 'erin · frank', dir: 'team-ldap (inside)', groups: '/engineering · —', roles: 'developer, user · user' } },
  { t: 'Who may connect', code: '✕ · ✓', cls: 'mix', path: ['spring-app', 'sidecar', 'team · corp'], stop: 'refused · connects',
    cmd: 'kubectl exec deploy/spring-app -- curl ldap://team-ldap… · curl ldap://corp-ldap…',
    res: 'team-ldap: Can\'t contact LDAP server (rbac) · corp-ldap: connects, No such object (ACL)',
    why: 'Inside the mesh, Istio decides who may connect. Outside it, only the server and the network can.' },
  { t: 'A change in LDAP', code: '+developer', cls: 'ok', path: ['admin', 'ldapmodify', 'corp-ldap'], stop: 'member added',
    cmd: 'ldapmodify … cn=engineering  add: member uid=dave,ou=people,dc=corp,dc=example',
    res: 'dave’s next token: groups /engineering, /finance · roles developer, user',
    why: 'The directory stays the source of truth: a group change there shows at the next login.',
    card: { user: 'dave', dir: 'corp-ldap (outside)', groups: '/engineering, /finance', roles: 'developer, user' } },
  { t: 'The outside one goes down', code: '500', cls: 'bad', path: ['client', 'Keycloak', 'corp-ldap'], stop: 'paused · timeout',
    cmd: 'docker pause corp-ldap',
    res: 'carol: 500 after 6 s · alice, erin: 200 · carol’s earlier token at the API: 200',
    why: 'Federation makes LDAP part of every login: know what still works without it.' },
]
const cur = computed(() => (s.value >= 1 ? steps[s.value - 1] : null))
</script>

<template>
  <div class="ld">
    <div class="list">
      <div v-for="(st, i) in steps" :key="st.t" class="it" :class="{ done: s > i + 1, now: s === i + 1 }">
        <span class="no mono">{{ i + 1 }}</span>
        <span class="tl">{{ st.t }}</span>
        <span class="code mono" :class="[st.cls, { on: s >= i + 1 }]">{{ st.code }}</span>
      </div>
    </div>

    <div class="intro" :class="{ on: s === 0 }">
      <p><b>make demo-ldap</b> · nine steps, 15 checks, each step with a <span class="why">Why:</span> line.</p>
      <p class="mono small">make ldap first · corp-ldap outside the cluster, team-ldap inside · cleans up after itself</p>
    </div>

    <div class="path" :class="{ on: s >= 1 }">
      <div class="node mono" style="left: 0">{{ cur?.path[0] }}</div>
      <div class="node mono mid" style="left: 200px">{{ cur?.path[1] }}</div>
      <div class="node mono end" :class="cur?.cls" style="left: 400px">{{ cur?.path[2] }}<small>{{ cur?.stop }}</small></div>
      <div class="rail" />
      <div v-if="cur" :key="s" class="pkt" :class="cur.cls" />
    </div>

    <Transition name="def" mode="out-in">
      <div v-if="cur" :key="s" class="term mono">
        <div class="cmd">$ {{ cur.cmd }}</div>
        <div class="res"><span class="code" :class="cur.cls">{{ cur.code }}</span> {{ cur.res }}</div>
        <div class="pv"><b>Why:</b> {{ cur.why }}</div>
      </div>
    </Transition>

    <Transition name="def" mode="out-in">
      <div v-if="cur?.card" :key="'c' + s" class="ucard">
        <div class="cc"><small class="mono">user</small><b>{{ cur.card.user }}</b></div>
        <div class="cc"><small class="mono">from</small><b>{{ cur.card.dir }}</b></div>
        <div class="cc"><small class="mono">groups claim</small><b>{{ cur.card.groups }}</b></div>
        <div class="cc"><small class="mono">realm roles</small><b>{{ cur.card.roles }}</b></div>
      </div>
    </Transition>
  </div>
</template>

<style scoped>
.ld { --navy: #14213d; --blue: #2459c9; --orange: #c2570c; --red: #c0392b; --violet: #7b3fbf; --green: #1f8a5b; --amber: #b7791f; --muted: #7a8496;
  position: relative; width: 894px; height: 380px; margin-top: 0.8rem; }
.mono { font-family: 'JetBrains Mono', monospace; }
.ok { --c: var(--green); --cbg: #e7f5ee; } .bad { --c: var(--red); --cbg: #fbe3e0; }
.info { --c: var(--violet); --cbg: #f3effa; } .mix { --c: var(--orange); --cbg: #fbe9dc; }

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

.intro { position: absolute; left: 290px; top: 110px; width: 600px; opacity: 0; transition: opacity 0.4s; }
.intro.on { opacity: 1; }
.intro p { margin: 0 0 0.4rem !important; font-size: 0.9rem; color: #1b2433; }
.intro .small { font-size: 0.62rem; color: var(--muted); }
.why { color: #b5179e; font-weight: 700; }

.path { position: absolute; left: 290px; top: 0; width: 604px; height: 70px; opacity: 0; transition: opacity 0.4s; }
.path.on { opacity: 1; }
.node { position: absolute; top: 8px; width: 160px; height: 50px; padding: 0.3rem 0.5rem; border-radius: 10px; background: #fff;
  border: 1.5px solid #c9d2e3; font-size: 0.66rem; font-weight: 700; color: var(--navy); z-index: 1; display: flex; flex-direction: column; justify-content: center; }
.node.mid { color: var(--muted); font-weight: 600; }
.node.end { width: 204px; border-color: var(--c, #c9d2e3); background: var(--cbg, #fff); }
.node small { display: block; font-size: 0.48rem; font-weight: 700; color: var(--c); }
.rail { position: absolute; left: 150px; right: 190px; top: 33px; height: 2px; background: #d5dcea; }
.pkt { position: absolute; top: 27px; left: 160px; width: 14px; height: 14px; border-radius: 50%; background: var(--c); z-index: 2;
  box-shadow: 0 0 0 4px color-mix(in srgb, var(--c) 25%, transparent); animation: go 0.9s ease-in-out forwards; }
@keyframes go { 0% { left: 160px; } 100% { left: 386px; } }

.term { position: absolute; left: 290px; top: 86px; width: 604px; padding: 0.6rem 0.75rem; border-radius: 12px; background: #0f1a2e; color: #dfe6f3; }
.cmd { font-size: 0.56rem; color: #f3c969; white-space: pre-wrap; word-break: break-all; }
.res { margin-top: 0.45rem; font-size: 0.56rem; line-height: 1.45; }
.res .code { margin-right: 0.3rem; }
.pv { margin-top: 0.55rem; padding-top: 0.45rem; border-top: 1px solid #2a3a58; font: 400 0.66rem 'Inter', sans-serif; color: #f0b7e3; }
.pv b { color: #ff7ad9; }

.ucard { position: absolute; left: 290px; top: 222px; width: 604px; display: grid; grid-template-columns: repeat(4, 1fr); gap: 0.35rem; }
.cc { padding: 0.3rem 0.45rem; border-radius: 9px; border: 1.5px solid var(--green); background: #e7f5ee; }
.cc small { display: block; font-size: 0.44rem; color: var(--muted); }
.cc b { font-size: 0.58rem; color: var(--green); }

.def-enter-active, .def-leave-active { transition: opacity 0.25s; }
.def-enter-from, .def-leave-to { opacity: 0 !important; }
</style>
