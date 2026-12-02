<script setup lang="ts">
// Dynamic client registration, from the foundation to the advanced case (backup slide b-dcr). Needs `clicks: 6`.
// Left: the five levels. Right: admin, app, publisher and Keycloak, with the messages of the current level.
// Click 0: static clients, written by an admin (the POC today: realm-configmap.yaml).
// Click 1: RFC 7591: the app POSTs its metadata and gets client_id, secret and a registration access token.
// Click 2: who may register: anonymous is refused (Trusted Hosts), an admin hands out an initial access token.
// Click 3: registration policies limit scopes and mappers; roles stay an admin decision.
// Click 4: RFC 7592: the app reads, updates and deletes its own client with the registration access token.
// Click 5: software statement: a publisher signs the metadata; Keycloak would verify the signature.
// Click 6: Keycloak 26.7 rejects the field (400), so a registration service in front checks it (doc/TODO.md item 2).
// Everything here was measured on the cluster with scripts/demo-dcr.sh; see doc/dynamic-client-registration.md.
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => Math.min(Math.max($clicks.value, 0), 6))
const on = (n: number) => ({ on: s.value >= n, now: s.value === n })
const only = (...n: number[]) => ({ on: n.includes(s.value) })

const levels = [
  { k: 'Static clients', d: 'an admin creates every client', from: 0, to: 0 },
  { k: 'Self-registration', d: 'RFC 7591 · the app sends its metadata', from: 1, to: 1 },
  { k: 'Gatekeeping', d: 'initial access token + policies', from: 2, to: 3 },
  { k: 'Self-management', d: 'RFC 7592 · read, update, delete', from: 4, to: 4 },
  { k: 'Software statement', d: 'trust from a signature, not an admin', from: 5, to: 6 },
]
const lvl = (l: { from: number, to: number }) => ({ on: s.value >= l.from, now: s.value >= l.from && s.value <= l.to })

const reqLabel = computed(() => [
  '', 'POST /clients-registrations · client_name, grant_types, redirect_uris',
  'POST · Authorization: Bearer <initial access token>', 'POST · Bearer <IAT> · scope=reports?',
  'POST · Bearer <IAT>', 'POST · software_statement=eyJ… (signed metadata)', 'POST · statement',
][s.value])

const defs: Record<number, [string, string]> = {
  0: ['Static client', 'written by an admin in the realm (our realm-configmap.yaml); the app gets its id and secret out of band.'],
  1: ['RFC 7591', 'the app registers itself at registration_endpoint (from discovery) and gets its own credentials back.'],
  2: ['Initial access token', 'a one-time ticket from an admin (count, expiry). Without one, Trusted Hosts refuses: 403.'],
  3: ['Registration policy', 'limits what a new client may ask for: scopes, protocol mappers, number of clients. Not roles.'],
  4: ['RFC 7592', 'the registration access token manages this one client. Every PUT returns a new one; the old one stops working.'],
  5: ['Software statement', 'a JWT signed by a publisher the server trusts. Signed values win over the plain JSON.'],
  6: ['In Keycloak 26.7', 'the field is unknown: 400 before any policy runs. A small service in front has to verify it.'],
}
</script>

<template>
  <div class="dx">
    <!-- the levels -->
    <div class="lad">
      <div class="lt mono">foundation</div>
      <div v-for="(l, i) in levels" :key="l.k" class="rung" :class="lvl(l)">
        <span class="no mono">{{ i + 1 }}</span>
        <div><b>{{ l.k }}</b><small>{{ l.d }}</small></div>
      </div>
      <div class="lt mono">advanced</div>
    </div>

    <svg class="wires" viewBox="0 0 894 330">
      <defs>
        <marker id="dx-a" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">
          <path d="M0,0 L10,5 L0,10 z" fill="context-stroke" />
        </marker>
      </defs>
      <!-- admin → Keycloak: static client (0) / initial access token (2-4) -->
      <path class="w adm" :class="{ on: s === 0 || (s >= 2 && s <= 4) }" d="M392,24 C560,24 610,84 726,84" marker-end="url(#dx-a)" />
      <!-- admin → app: credentials (0) / IAT out of band (2-4) -->
      <path class="w adm dash" :class="{ on: s === 0 || (s >= 2 && s <= 4) }" d="M316,50 L316,226" marker-end="url(#dx-a)" />
      <!-- app → Keycloak: registration request -->
      <path class="w app" :class="{ on: s >= 1 }" d="M392,244 L726,244" marker-end="url(#dx-a)" />
      <!-- Keycloak → app: 201 -->
      <path class="w kc" :class="{ on: s >= 1 && s <= 5 }" d="M726,264 L394,264" marker-end="url(#dx-a)" />
      <!-- app ↔ Keycloak: manage -->
      <path class="w mg" :class="{ on: s === 4 }" d="M394,284 L726,284" marker-start="url(#dx-a)" marker-end="url(#dx-a)" />
      <!-- publisher → app: signed statement -->
      <path class="w pub" :class="{ on: s >= 5 }" d="M520,50 C520,150 420,160 390,228" marker-end="url(#dx-a)" />
      <!-- publisher's key → Keycloak / registration service -->
      <path class="w pub dash" :class="only(5)" d="M670,24 C700,24 705,70 726,76" marker-end="url(#dx-a)" />
      <path class="w pub dash" :class="only(6)" d="M650,50 L650,226" marker-end="url(#dx-a)" />
    </svg>

    <!-- actors -->
    <div class="act admin" :class="{ dim: s === 1 || s >= 5 }" style="left: 242px; top: 0">
      <span class="i-carbon-user-admin ic" /><div><b>Admin</b><small>realm-management</small></div>
    </div>
    <div class="act pubr" :class="on(5)" style="left: 470px; top: 0">
      <span class="i-carbon-certificate ic" /><div><b>Software publisher</b><small>signs the app’s metadata</small></div>
    </div>
    <div class="act appb" style="left: 242px; top: 226px">
      <span class="i-carbon-application ic" /><div><b>App</b><small>partner-batch</small></div>
    </div>
    <div class="act reg" :class="on(6)" style="left: 520px; top: 226px">
      <span class="i-carbon-security ic" /><div><b>Registration service</b><small>verifies, then registers</small></div>
    </div>

    <!-- message labels -->
    <span class="lbl adm" :class="only(0)" style="left: 400px; top: 4px">creates the client by hand</span>
    <span class="lbl adm" :class="only(2, 3, 4)" style="left: 400px; top: 4px">creates an initial access token · 1 use · 5 min</span>
    <span class="lbl adm v" :class="only(0)" style="left: 324px; top: 128px">id + secret, out of band</span>
    <span class="lbl adm v" :class="only(2, 3, 4)" style="left: 324px; top: 128px">IAT, out of band</span>
    <span class="lbl pub" :class="on(5)" style="left: 470px; top: 150px">signed software statement (JWT)</span>
    <span class="lbl app" :class="{ on: s >= 1 }" style="left: 410px; top: 229px" :key="'r' + s">{{ reqLabel }}</span>
    <span class="lbl kc" :class="{ on: s >= 1 && s <= 5 }" style="left: 410px; top: 270px">201 · client_id · client_secret · registration_access_token</span>
    <span class="lbl mg" :class="only(4)" style="left: 410px; top: 290px">GET · PUT · DELETE registration_client_uri · Bearer &lt;RAT&gt;</span>
    <span class="chip red stamp" :class="only(2)" style="left: 400px; top: 296px">no token → 403 Trusted Hosts</span>

    <!-- Keycloak -->
    <div class="kc-box">
      <div class="kt"><b>Keycloak</b><small class="mono">realm demo</small></div>
      <div class="sec mono">clients</div>
      <div class="row">
        <span class="cl">oauth2-proxy</span><span class="cl">cli-client</span>
        <span class="cl new" :class="on(1)">partner-batch</span>
      </div>
      <div class="sec mono" :class="on(3)">registration policies</div>
      <div class="row">
        <span class="pol" :class="on(2)">Trusted Hosts</span>
        <span class="pol" :class="on(3)">Allowed Client Scopes</span>
        <span class="pol" :class="on(3)">Mapper types</span>
        <span class="pol" :class="on(3)">Max clients</span>
      </div>
      <div class="note" :class="only(3)">roles stay an admin decision</div>
      <div class="note mg" :class="only(4)">↻ new RAT on every PUT</div>
      <div class="note pub" :class="only(5)">per RFC 7591: verify signature → signed values win</div>
      <div class="note red" :class="only(6)">✕ software_statement → 400<br>the service sends plain RFC 7591</div>
    </div>

    <!-- definition of the current level -->
    <Transition name="def" mode="out-in">
      <div v-if="defs[s]" :key="s" class="def"><b class="mono">{{ defs[s][0] }}</b>{{ defs[s][1] }}</div>
    </Transition>
  </div>
</template>

<style scoped>
.dx { --navy: #14213d; --blue: #2459c9; --orange: #c2570c; --red: #c0392b; --violet: #7b3fbf; --green: #1f8a5b; --teal: #0e7c86; --muted: #7a8496;
  position: relative; width: 894px; height: 380px; margin-top: 0.8rem; }
.mono { font-family: 'JetBrains Mono', monospace; }

/* levels */
.lad { position: absolute; left: 0; top: 0; width: 214px; display: flex; flex-direction: column; gap: 6px; }
.lt { font-size: 0.48rem; text-transform: uppercase; letter-spacing: 0.1em; color: var(--muted); }
.rung { display: flex; align-items: center; gap: 0.5rem; height: 50px; padding: 0 0.55rem; border-radius: 10px; background: #fff;
  border: 1px solid #e6eaf2; opacity: 0.35; transition: all 0.4s; }
.rung.on { opacity: 1; }
.rung.now { border-color: var(--blue); box-shadow: 0 0 0 3px rgba(36, 89, 201, 0.15); }
.rung .no { flex: none; width: 1.3rem; height: 1.3rem; border-radius: 50%; display: grid; place-items: center; font-size: 0.6rem; font-weight: 700;
  color: #fff; background: #b8c3d8; transition: background 0.4s; }
.rung.on .no { background: var(--blue); }
.rung b { display: block; font-size: 0.7rem; color: var(--navy); }
.rung small { font-size: 0.5rem; color: var(--muted); line-height: 1.25; }

/* wires */
.wires { position: absolute; inset: 0; width: 894px; height: 330px; overflow: visible; pointer-events: none; }
.w { fill: none; stroke-width: 2; opacity: 0; transition: opacity 0.4s; }
.w.on { opacity: 1; stroke-dasharray: 600; stroke-dashoffset: 600; animation: draw 0.7s ease-out forwards; }
.w.dash.on { stroke-dasharray: 5 4; stroke-dashoffset: 0; animation: none; }
@keyframes draw { to { stroke-dashoffset: 0; } }
.w.adm { stroke: var(--navy); } .w.app { stroke: var(--blue); } .w.kc { stroke: var(--green); }
.w.mg { stroke: var(--orange); } .w.pub { stroke: var(--violet); }

/* actors */
.act { position: absolute; height: 50px; padding: 0 0.6rem; border-radius: 12px; background: #fff; border: 1.5px solid #c9d2e3;
  display: flex; align-items: center; gap: 0.5rem; transition: all 0.45s; }
.act b { display: block; font-size: 0.72rem; color: var(--navy); }
.act small { font-size: 0.48rem; color: var(--muted); }
.act .ic { font-size: 1.1rem; color: var(--navy); }
.admin { width: 150px; } .appb { width: 150px; border-color: var(--blue); } .appb .ic { color: var(--blue); }
.admin.dim { opacity: 0.35; }
.pubr { width: 200px; border-color: var(--violet); background: #f3effa; opacity: 0; transform: translateY(-8px); }
.pubr .ic { color: var(--violet); }
.reg { width: 160px; border-color: var(--teal); background: #e6f4f5; opacity: 0; transform: translateY(8px); z-index: 2; }
.reg .ic { color: var(--teal); }
.pubr.on, .reg.on { opacity: 1; transform: none; }

/* labels */
.lbl { position: absolute; font: 600 0.5rem 'JetBrains Mono', monospace; white-space: nowrap; opacity: 0; transition: opacity 0.35s 0.3s; }
.lbl.on { opacity: 1; }
.lbl.v { transform: none; }
.lbl.adm { color: var(--navy); } .lbl.app { color: var(--blue); } .lbl.kc { color: var(--green); }
.lbl.mg { color: var(--orange); } .lbl.pub { color: var(--violet); }
.chip { position: absolute; padding: 0.08rem 0.45rem; border-radius: 99px; font: 700 0.5rem 'JetBrains Mono', monospace; opacity: 0; transition: opacity 0.35s 0.4s; }
.chip.red { background: #fbe3e0; color: var(--red); }
.chip.on { opacity: 1; }

/* Keycloak */
.kc-box { position: absolute; left: 728px; top: 60px; width: 166px; height: 238px; padding: 0.45rem 0.55rem; border-radius: 14px;
  background: #fff; border: 1.5px solid var(--navy); }
.kt b { font-size: 0.8rem; color: var(--navy); } .kt small { margin-left: 0.3rem; font-size: 0.48rem; color: var(--muted); }
.sec { margin-top: 0.45rem; font-size: 0.46rem; text-transform: uppercase; letter-spacing: 0.08em; color: var(--muted); transition: color 0.4s; }
.sec.on { color: var(--blue); }
.row { display: flex; flex-wrap: wrap; gap: 0.22rem; margin-top: 0.2rem; }
.cl, .pol { padding: 0.05rem 0.4rem; border-radius: 6px; font: 600 0.48rem 'JetBrains Mono', monospace; }
.cl { background: #eef2fa; color: var(--navy); }
.cl.new { background: #e7f5ee; color: var(--green); opacity: 0; transform: scale(0.8); transition: all 0.4s 0.6s; }
.cl.new.on { opacity: 1; transform: none; }
.pol { background: #fbe9dc; color: var(--orange); opacity: 0; transform: scale(0.8); transition: all 0.35s; }
.pol.on { opacity: 1; transform: none; }
.note { margin-top: 0.4rem; padding: 0.2rem 0.4rem; border-radius: 6px; font: 700 0.48rem 'JetBrains Mono', monospace; line-height: 1.35;
  background: #eef2fa; color: var(--navy); opacity: 0; height: 0; padding-top: 0; padding-bottom: 0; overflow: hidden; transition: opacity 0.35s 0.3s; }
.note.on { opacity: 1; height: auto; padding-top: 0.2rem; padding-bottom: 0.2rem; }
.note.mg { background: #fbe9dc; color: var(--orange); }
.note.pub { background: #f3effa; color: var(--violet); }
.note.red { background: #fbe3e0; color: var(--red); }

/* definition */
.dx > .def { position: absolute; left: 0; top: 340px; max-width: 894px; display: flex; align-items: baseline; gap: 0.5rem;
  font-size: 0.66rem; color: #1b2433; white-space: nowrap; }
.def b { font-size: 0.6rem; color: var(--blue); text-transform: uppercase; letter-spacing: 0.05em; }
.def-enter-active, .def-leave-active { transition: opacity 0.25s; }
.def-enter-from, .def-leave-to { opacity: 0 !important; }
</style>
