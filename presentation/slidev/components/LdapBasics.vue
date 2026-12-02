<script setup lang="ts">
// LDAP in five minutes (backup slide b-ldap). Needs `clicks: 5`.
// The corp directory of the lab (ldap/ldif/corp.ldif) as a tree, built up click by click.
// Click 0: the root, dc=corp,dc=example.   Click 1: the organizational units.
// Click 2: the entries, and carol's entry with its attributes.
// Click 3: carol's DN, read from the entry up to the root; the path lights up in the tree.
// Click 4: groups: groupOfNames lists its members by DN.
// Click 5: what Keycloak does with it: bind (the password check), search, and the ACL.
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => Math.min(Math.max($clicks.value, 0), 5))
const on = (n: number) => ({ on: s.value >= n, now: s.value === n })
const path = computed(() => s.value === 3)

const defs: Record<number, [string, string]> = {
  0: ['Directory', 'a tree of entries, built for many reads and few writes: people, groups, machines.'],
  1: ['ou', 'organizational unit: a folder in the tree. Here people, groups and service accounts.'],
  2: ['Entry', 'a set of attributes. Its objectClass says which ones it must and may have (inetOrgPerson: uid, cn, sn, mail).'],
  3: ['DN', 'distinguished name: the entry’s own RDN, then its parent’s DN, up to the root. Unique in the directory.'],
  4: ['groupOfNames', 'a group lists its members by DN. Keycloak finds carol’s groups with (member=<her DN>).'],
  5: ['Bind', 'log in to the directory with a DN and a password. Keycloak checks a password by binding as the user.'],
}
</script>

<template>
  <div class="lb">
    <svg class="wires" viewBox="0 0 894 330">
      <g class="w" :class="on(1)">
        <path d="M280,36 C280,52 75,52 75,70" /><path d="M280,36 L280,70" /><path d="M280,36 C280,52 485,52 485,70" />
      </g>
      <g class="w" :class="on(2)">
        <path d="M30,104 L30,157 L42,157" /><path d="M30,104 L30,207 L42,207" />
        <path d="M230,104 L230,157 L242,157" /><path d="M230,104 L230,207 L242,207" />
        <path d="M430,104 L430,157 L442,157" />
      </g>
      <g class="w path" :class="{ on: path }">
        <path d="M75,140 L75,104" /><path d="M75,70 C75,52 280,52 280,36" />
      </g>
      <g class="w mem" :class="on(4)">
        <path d="M242,157 L184,157" /><path d="M242,207 L184,207" />
      </g>
    </svg>

    <!-- tree -->
    <div class="nd root" :class="[on(0), { hl: path }]" style="left: 170px; top: 0"><b>dc=corp,dc=example</b><small>root</small></div>
    <div class="nd ou" :class="[on(1), { hl: path }]" style="left: 10px; top: 70px"><b>ou=people</b></div>
    <div class="nd ou" :class="on(1)" style="left: 210px; top: 70px"><b>ou=groups</b></div>
    <div class="nd ou" :class="on(1)" style="left: 410px; top: 70px"><b>ou=services</b></div>
    <div class="nd ent" :class="[on(2), { hl: path }]" style="left: 42px; top: 140px"><b>uid=carol</b><small>inetOrgPerson</small></div>
    <div class="nd ent" :class="on(2)" style="left: 42px; top: 190px"><b>uid=dave</b><small>inetOrgPerson</small></div>
    <div class="nd grp" :class="on(2)" style="left: 242px; top: 140px"><b>cn=engineering</b><small>groupOfNames</small></div>
    <div class="nd grp" :class="on(2)" style="left: 242px; top: 190px"><b>cn=finance</b><small>groupOfNames</small></div>
    <div class="nd svc" :class="on(2)" style="left: 442px; top: 140px"><b>cn=keycloak</b><small>bind account</small></div>
    <span class="mlbl" :class="on(4)" style="left: 186px; top: 141px">member</span>
    <span class="mlbl" :class="on(4)" style="left: 186px; top: 191px">member</span>

    <!-- carol's entry -->
    <div class="card" :class="on(2)">
      <div class="ct mono">carol’s entry</div>
      <div class="dn mono" :class="{ big: s >= 3 }">
        <span class="k">dn:</span>
        <span class="p rdn">uid=carol</span>,<span class="p par">ou=people</span>,<span class="p rt">dc=corp,dc=example</span>
      </div>
      <div class="lab mono" :class="on(3)"><span class="rdn">RDN</span><span class="par">parent</span><span class="rt">root</span></div>
      <div class="at mono"><span class="k">objectClass:</span> inetOrgPerson</div>
      <div class="at mono"><span class="k">uid:</span> carol</div>
      <div class="at mono"><span class="k">cn:</span> Carol Corp</div>
      <div class="at mono"><span class="k">mail:</span> carol@corp.example</div>
      <div class="at mono pw"><span class="k">userPassword:</span> {SSHA}… <em>bind only, never read</em></div>
      <div class="at mono grpl" :class="on(4)"><span class="k">her groups:</span> search ou=groups (member=uid=carol,…)</div>
    </div>

    <!-- operations -->
    <div class="ops" :class="on(5)">
      <div class="op"><b class="mono">bind</b><span>DN + password → ok, or <code>49 invalid credentials</code>. Keycloak binds <i>as carol</i>: that is the password check.</span></div>
      <div class="op"><b class="mono">search</b><span>base · scope · filter: <code>ou=people</code> · one level · <code>(&amp;(uid=carol)(objectClass=inetOrgPerson))</code></span></div>
      <div class="op acl"><b class="mono">ACL</b><span>anonymous: sees nothing · <code>cn=keycloak</code>: reads users and groups, no passwords</span></div>
    </div>

    <Transition name="def" mode="out-in">
      <div v-if="defs[s]" :key="s" class="def"><b class="mono">{{ defs[s][0] }}</b>{{ defs[s][1] }}</div>
    </Transition>
  </div>
</template>

<style scoped>
.lb { --navy: #14213d; --blue: #2459c9; --orange: #c2570c; --red: #c0392b; --violet: #7b3fbf; --green: #1f8a5b; --teal: #0e7c86; --muted: #7a8496;
  position: relative; width: 894px; height: 380px; margin-top: 0.8rem; }
.mono { font-family: 'JetBrains Mono', monospace; }
.wires { position: absolute; inset: 0; width: 894px; height: 330px; overflow: visible; pointer-events: none; }
.w { fill: none; stroke: #b8c3d8; stroke-width: 1.6; opacity: 0; transition: opacity 0.4s; }
.w path { fill: none; }
.w.on { opacity: 1; }
.w.path { stroke: var(--orange); stroke-width: 3; }
.w.mem { stroke: var(--violet); stroke-dasharray: 4 3; }

.nd { position: absolute; height: 34px; padding: 0 0.6rem; border-radius: 9px; background: #fff; border: 1.5px solid #c9d2e3;
  display: flex; align-items: center; justify-content: space-between; gap: 0.4rem; opacity: 0; transform: translateY(-6px); transition: all 0.4s; }
.nd.on { opacity: 1; transform: none; }
.nd b { font: 700 0.62rem 'JetBrains Mono', monospace; color: var(--navy); white-space: nowrap; }
.nd small { font-size: 0.46rem; color: var(--muted); white-space: nowrap; }
.root { width: 220px; height: 36px; background: var(--navy); border-color: var(--navy); }
.root b { color: #fff; } .root small { color: #aeb7cc; }
.ou { width: 130px; justify-content: center; background: #eef2fa; }
.ent { width: 142px; border-color: var(--blue); }
.grp { width: 160px; border-color: var(--violet); }
.svc { width: 150px; border-color: var(--teal); }
.nd.hl { border-color: var(--orange); box-shadow: 0 0 0 3px rgba(194, 87, 12, 0.18); }
.root.hl { background: var(--orange); border-color: var(--orange); }
.mlbl { position: absolute; font: 700 0.44rem 'JetBrains Mono', monospace; color: var(--violet); opacity: 0; transition: opacity 0.3s 0.3s; }
.mlbl.on { opacity: 1; }

.card { position: absolute; left: 610px; top: 0; width: 284px; padding: 0.5rem 0.65rem; border-radius: 12px; background: #0f1a2e; color: #dfe6f3;
  opacity: 0; transform: translateX(10px); transition: all 0.45s; }
.card.on { opacity: 1; transform: none; }
.ct { font-size: 0.46rem; text-transform: uppercase; letter-spacing: 0.08em; color: #8fa0bf; margin-bottom: 0.3rem; }
.dn { font-size: 0.52rem; line-height: 1.5; transition: font-size 0.3s; }
.dn.big { font-size: 0.56rem; }
.k { color: #8fa0bf; }
.p { padding: 0 0.15rem; border-radius: 4px; transition: background 0.3s; }
.dn.big .rdn { background: rgba(36, 89, 201, 0.45); }
.dn.big .par { background: rgba(194, 87, 12, 0.45); }
.dn.big .rt { background: rgba(31, 138, 91, 0.45); }
.lab { display: flex; gap: 0.6rem; font-size: 0.44rem; height: 0; overflow: hidden; opacity: 0; transition: opacity 0.3s; }
.lab.on { height: auto; opacity: 1; margin: 0.15rem 0 0.25rem; }
.lab .rdn { color: #8db0ff; } .lab .par { color: #f3a86b; } .lab .rt { color: #6fd3a5; }
.at { font-size: 0.52rem; line-height: 1.55; }
.at.pw em { font-style: normal; color: #ff9b8f; font-size: 0.46rem; margin-left: 0.2rem; }
.grpl { color: #c9a8f5; height: 0; overflow: hidden; opacity: 0; transition: opacity 0.3s; }
.grpl.on { height: auto; opacity: 1; margin-top: 0.2rem; }

.ops { position: absolute; left: 0; top: 248px; width: 894px; display: grid; grid-template-columns: 1fr 1.25fr 1fr; gap: 0.5rem;
  opacity: 0; transform: translateY(8px); transition: all 0.45s; }
.ops.on { opacity: 1; transform: none; }
.op { display: flex; flex-direction: column; gap: 0.15rem; padding: 0.35rem 0.55rem; border-radius: 10px; background: #fff; border: 1px solid #e6eaf2;
  border-left: 4px solid var(--blue); }
.op.acl { border-left-color: var(--red); }
.op b { font-size: 0.62rem; color: var(--navy); }
.op span { font-size: 0.56rem; line-height: 1.35; color: #1b2433; }
.op code { font-size: 0.5rem; }

.lb > .def { position: absolute; left: 0; top: 345px; max-width: 894px; display: flex; align-items: baseline; gap: 0.5rem;
  font-size: 0.66rem; color: #1b2433; white-space: nowrap; }
.def b { font-size: 0.6rem; color: var(--blue); text-transform: uppercase; letter-spacing: 0.05em; }
.def-enter-active, .def-leave-active { transition: opacity 0.25s; }
.def-enter-from, .def-leave-to { opacity: 0 !important; }
</style>
