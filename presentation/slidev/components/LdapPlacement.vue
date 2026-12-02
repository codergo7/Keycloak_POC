<script setup lang="ts">
// An LDAP directory inside the cluster vs outside it (backup slide b-ldap-where). Needs `clicks: 6`.
// Measured with scripts/demo-ldap.sh (steps 7 and 9).
// Click 1: Keycloak → team-ldap (inside): mTLS between the sidecars, an AuthorizationPolicy admits only Keycloak.
// Click 2: the Spring pod tries team-ldap: refused by Envoy's network rbac filter.
// Click 3: Keycloak → corp-ldap (outside): a Service without selector + EndpointSlice; no sidecar there, so plain text.
// Click 4: the Spring pod tries corp-ldap: it connects; only the LDAP server's ACL protects the data.
// Click 5: what to do in production.   Click 6: corp-ldap goes down.
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => Math.min(Math.max($clicks.value, 0), 6))
const on = (n: number) => ({ on: s.value >= n, now: s.value === n })
const only = (...n: number[]) => ({ on: n.includes(s.value) })

const defs: Record<number, [string, string]> = {
  0: ['Two places', 'team-ldap is a pod in the mesh. corp-ldap is a container next to the cluster, like a company server.'],
  1: ['Inside', 'both ends have a sidecar, so LDAP gets mTLS for free, and the policy can name Keycloak’s identity.'],
  2: ['Network rbac', 'LDAP is plain TCP: the policy matches identities and ports. Any other identity is refused.'],
  3: ['Outside', 'the Service gives it a name, the EndpointSlice its IP. No sidecar at the other end: plain LDAP.'],
  4: ['No mesh, no policy', 'Istio can’t protect a server outside the mesh: any pod can connect. Only its ACL hides the data.'],
  5: ['Production', 'encrypt and restrict the hop yourself: LDAPS, egress control, a firewall on the LDAP side.'],
  6: ['Outage', 'federated users depend on the directory at every login. Already issued tokens keep working.'],
}
</script>

<template>
  <div class="lp">
    <!-- the cluster -->
    <div class="cluster"><span class="cl-t mono">kind cluster · Istio mesh</span></div>
    <div class="ns" style="left: 210px; top: 20px; width: 220px; height: 236px"><span class="ns-t mono">ns identity</span></div>
    <div class="ns" style="left: 16px; top: 150px; width: 168px; height: 106px"><span class="ns-t mono">ns spring-api</span></div>
    <div class="ns" style="left: 456px; top: 150px; width: 140px; height: 106px"><span class="ns-t mono">ns directory</span></div>

    <div class="pod kc" style="left: 226px; top: 46px">
      <b>Keycloak</b><span class="side mono">sidecar</span>
      <small class="mono">sa/keycloak</small>
    </div>
    <div class="chip svc mono" :class="on(3)" style="left: 226px; top: 138px">Service corp-ldap<br><small>no selector</small></div>
    <div class="chip svc mono" :class="on(3)" style="left: 226px; top: 190px">EndpointSlice<br><small>→ the container’s IP:389</small></div>

    <div class="pod sp" :class="{ bad: s === 2 || s === 4 }" style="left: 30px; top: 176px">
      <b>spring-app</b><span class="side mono">sidecar</span>
      <small class="mono">sa/default</small>
    </div>
    <div class="pod tl" style="left: 468px; top: 176px">
      <b>team-ldap</b><span class="side mono">sidecar</span>
      <small class="mono">OpenLDAP</small>
    </div>
    <div class="chip pol mono" :class="on(1)" style="left: 456px; top: 132px">AuthorizationPolicy: only sa/keycloak</div>

    <!-- outside -->
    <div class="net"><span class="net-t mono">Docker network kind · outside the cluster</span></div>
    <div class="pod cp" :class="{ down: s === 6 }" style="left: 676px; top: 40px">
      <b>corp-ldap</b><span class="side none mono">no sidecar</span>
      <small class="mono">a container IP · ACL only</small>
    </div>

    <svg class="wires" viewBox="0 0 894 330">
      <defs>
        <marker id="lp-a" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto">
          <path d="M0,0 L10,5 L0,10 z" fill="context-stroke" />
        </marker>
      </defs>
      <!-- Keycloak → team-ldap: mTLS -->
      <path class="w mtls" :class="on(1)" d="M386,96 C440,96 440,200 466,204" marker-end="url(#lp-a)" />
      <!-- spring → team-ldap: refused -->
      <path class="w bad" :class="only(2)" d="M100,236 L100,286 L520,286 L520,240" marker-end="url(#lp-a)" />
      <!-- Keycloak → corp-ldap: plain -->
      <path class="w plain" :class="on(3)" d="M386,70 L674,70" marker-end="url(#lp-a)" />
      <!-- spring → corp-ldap: connects -->
      <path class="w plain dash" :class="only(4)" d="M100,174 L100,8 L780,8 L780,38" marker-end="url(#lp-a)" />
    </svg>
    <span class="tag ok mono" :class="on(1)" style="left: 400px; top: 128px">🔒 mTLS</span>
    <span class="tag bad mono" :class="only(2)" style="left: 250px; top: 290px">✕ refused · rbac</span>
    <span class="tag warn mono" :class="on(3)" style="left: 470px; top: 52px">⚠ plain LDAP</span>
    <span class="tag warn mono" :class="only(4)" style="left: 300px; top: -8px">connects ✓ · only the LDAP ACL stops it</span>

    <!-- production -->
    <div class="box fix" :class="only(5)">
      <div class="bt mono">in production</div>
      <div class="li"><b>Encrypt:</b> ldaps:// (636) or StartTLS, CA in Keycloak’s truststore</div>
      <div class="li"><b>Restrict egress:</b> REGISTRY_ONLY + ServiceEntry, egress gateway, NetworkPolicy</div>
      <div class="li"><b>On the LDAP side:</b> firewall, a read-only bind account, no anonymous reads</div>
      <div class="li"><b>Secrets:</b> bind password from a vault, not the realm DB</div>
    </div>
    <div class="box out" :class="only(6)">
      <div class="bt mono">corp-ldap paused</div>
      <div class="li bad"><b>carol (corp):</b> 500 after ~6 s (timeouts)</div>
      <div class="li bad"><b>unknown user:</b> 500 too: every provider is asked</div>
      <div class="li ok"><b>alice (local), erin (team):</b> 200</div>
      <div class="li ok"><b>carol’s issued token:</b> still 200 at the API</div>
      <div class="li"><b>Plan:</b> two LDAP URLs, short timeouts, monitoring</div>
    </div>

    <Transition name="def" mode="out-in">
      <div v-if="defs[s]" :key="s" class="def"><b class="mono">{{ defs[s][0] }}</b>{{ defs[s][1] }}</div>
    </Transition>
  </div>
</template>

<style scoped>
.lp { --navy: #14213d; --blue: #2459c9; --orange: #c2570c; --red: #c0392b; --violet: #7b3fbf; --green: #1f8a5b; --teal: #0e7c86; --amber: #b7791f; --muted: #7a8496;
  position: relative; width: 894px; height: 380px; margin-top: 1rem; }
.mono { font-family: 'JetBrains Mono', monospace; }
.cluster { position: absolute; left: 0; top: 0; width: 612px; height: 312px; border-radius: 16px; border: 2px dashed #9fb0cf; background: rgba(238, 242, 250, 0.45); }
.net-t { position: absolute; left: 12px; bottom: 6px; font-size: 0.5rem; color: var(--orange); font-weight: 700; }
.cl-t { position: absolute; left: 12px; bottom: 6px; font-size: 0.5rem; color: var(--blue); font-weight: 700; }
.ns { position: absolute; border-radius: 12px; border: 1px solid #d5dcea; background: #fff; }
.ns-t { position: absolute; left: 8px; top: 3px; font-size: 0.44rem; color: var(--muted); }
.net { position: absolute; left: 650px; top: 0; width: 244px; height: 312px; border-radius: 16px; border: 2px dashed #e0b48f; background: rgba(251, 233, 220, 0.35); }

.pod { position: absolute; width: 140px; height: 62px; padding: 0.3rem 0.45rem; border-radius: 10px; background: #fff; border: 1.5px solid #c9d2e3;
  display: flex; flex-direction: column; justify-content: center; transition: all 0.4s; }
.pod.kc { width: 160px; border-color: var(--navy); }
.pod.cp { width: 200px; border-color: var(--orange); }
.pod.tl { width: 120px; border-color: var(--blue); }
.pod b { font-size: 0.68rem; color: var(--navy); }
.pod small { font-size: 0.44rem; color: var(--muted); }
.side { position: absolute; right: 6px; top: 6px; padding: 0.02rem 0.3rem; border-radius: 5px; background: #e4ecfb; color: var(--blue); font-size: 0.42rem; font-weight: 700; }
.side.none { background: #fbe9dc; color: var(--orange); }
.pod.bad { box-shadow: 0 0 0 3px rgba(192, 57, 43, 0.18); border-color: var(--red); }
.pod.down { opacity: 0.4; border-style: dashed; filter: grayscale(1); }

.chip { position: absolute; width: 160px; padding: 0.15rem 0.45rem; border-radius: 8px; font-size: 0.48rem; font-weight: 700; line-height: 1.3;
  opacity: 0; transform: scale(0.9); transition: all 0.35s 0.2s; }
.chip small { font-weight: 400; color: var(--muted); }
.chip.on { opacity: 1; transform: none; }
.chip.svc { background: #fbe9dc; color: var(--orange); }
.chip.pol { width: 140px; padding: 0.1rem 0.35rem; font-size: 0.42rem; background: #fbe3e0; color: var(--red); white-space: nowrap; width: auto; }

.wires { position: absolute; inset: 0; width: 894px; height: 330px; overflow: visible; pointer-events: none; }
.w { fill: none; stroke-width: 2.2; opacity: 0; transition: opacity 0.4s; }
.w.on { opacity: 1; stroke-dasharray: 900; stroke-dashoffset: 900; animation: draw 0.8s ease-out forwards; }
.w.dash.on, .w.bad.on { stroke-dasharray: 6 4; stroke-dashoffset: 0; animation: none; }
@keyframes draw { to { stroke-dashoffset: 0; } }
.w.mtls { stroke: var(--green); } .w.plain { stroke: var(--orange); } .w.bad { stroke: var(--red); }

.tag { position: absolute; padding: 0.05rem 0.4rem; border-radius: 99px; font-size: 0.48rem; font-weight: 700; white-space: nowrap; opacity: 0; transition: opacity 0.35s 0.4s; }
.tag.on { opacity: 1; }
.tag.ok { background: #e7f5ee; color: var(--green); } .tag.bad { background: #fbe3e0; color: var(--red); }
.tag.warn { background: #fdf3dc; color: var(--amber); }

.box { position: absolute; left: 662px; top: 116px; width: 222px; padding: 0.4rem 0.55rem; border-radius: 12px; background: #fff; border: 1px solid #e6eaf2;
  opacity: 0; transform: translateY(6px); transition: all 0.4s; }
.box.on { opacity: 1; transform: none; }
.box.fix { border-left: 4px solid var(--green); } .box.out { border-left: 4px solid var(--red); }
.bt { font-size: 0.46rem; text-transform: uppercase; letter-spacing: 0.08em; color: var(--muted); margin-bottom: 0.2rem; }
.li { font-size: 0.52rem; line-height: 1.4; color: #1b2433; margin-top: 0.15rem; }
.li b { color: var(--navy); }
.li.bad b { color: var(--red); } .li.ok b { color: var(--green); }

.lp > .def { position: absolute; left: 0; top: 345px; max-width: 894px; display: flex; align-items: baseline; gap: 0.5rem;
  font-size: 0.66rem; color: #1b2433; white-space: nowrap; }
.def b { font-size: 0.6rem; color: var(--blue); text-transform: uppercase; letter-spacing: 0.05em; }
.def-enter-active, .def-leave-active { transition: opacity 0.25s; }
.def-enter-from, .def-leave-to { opacity: 0 !important; }
</style>
