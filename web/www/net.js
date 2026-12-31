// Réseau de la page (plan WASM, étape 5 ; web/src/net.rs) : chaque socket de la VM est une
// WebSocket vers le relais (wasm/relay.mjs), `<relais>?to=hôte:port`. Le relais répond
// d'abord par un texte JSON ({fingerprint} une fois connecté, ou {error}), puis les octets passent
// en messages binaires dans les deux sens ; la fermeture est la fin du flux.
// TLS runs in the VM (epic #587, step 7): the relay carries ciphertext only. `&tls=1` (the relay
// making the TLS connection and seeing the plaintext) is asked only for the deprecated `relay-tls`
// socket option.
const EV_CONNECTED = 0, EV_DATA = 1, EV_EOF = 2, EV_ERROR = 3;

// Adresse réservée : l'écran natif de la page (IHM native, étape 10). Une socket vers
// « st-display:0 » ne passe pas par le relais : ses octets vont au <canvas> de la page (display,
// display.js par le Worker), et ce qui en revient arrive comme des données de la socket.
export const DISPLAY_ADDRESS = "st-display:0";

// relay : URL du relais (ws:// ou wss://), ou null (aucun : toute connexion échoue) ;
// event(id, kind, Uint8Array) : remis à la VM (web_net_event) puis réveil ;
// display : {open(id), send(id, octets), close(id)} pour l'écran de la page, ou null
export function vmnetImports(getInstance, relay, event, display = null) {
  const socks = new Map();
  const shown = new Set();
  const enc = new TextEncoder(), dec = new TextDecoder();
  const bytes = (p, n) => new Uint8Array(getInstance().exports.memory.buffer, p, n).slice();
  return {
    connect(id, p, n, tls) {
      const addr = dec.decode(bytes(p, n));
      if (addr === DISPLAY_ADDRESS && display && !tls) {
        shown.add(id);
        display.open(id);
        // remis après l'appel (la VM est en train d'exécuter l'op de connexion)
        setTimeout(() => event(id, EV_CONNECTED, new Uint8Array(0)), 0);
        return 0;
      }
      if (!relay) return -1;
      let ws;
      try {
        ws = new WebSocket(`${relay}?to=${encodeURIComponent(addr)}${tls ? "&tls=1" : ""}`);
      } catch (_) { return -1; }
      ws.binaryType = "arraybuffer";
      const s = { ws, open: false, done: false };
      socks.set(id, s);
      const finish = (kind, data) => { if (!s.done) { s.done = true; event(id, kind, data); } };
      ws.onmessage = (e) => {
        if (typeof e.data === "string") {
          let m = {};
          try { m = JSON.parse(e.data); } catch (_) { m = { error: "bad relay reply" }; }
          if (m.error) finish(EV_ERROR, enc.encode(m.error));
          else { s.open = true; event(id, EV_CONNECTED, enc.encode(m.fingerprint ?? "")); }
        } else event(id, EV_DATA, new Uint8Array(e.data));
      };
      ws.onerror = () => { if (!s.open) finish(EV_ERROR, enc.encode("network relay unreachable")); };
      ws.onclose = () => finish(s.open ? EV_EOF : EV_ERROR, enc.encode(s.open ? "" : "connection refused"));
      return 0;
    },
    send(id, p, n) {
      if (shown.has(id)) return display.send(id, bytes(p, n));
      const s = socks.get(id);
      if (s && s.ws.readyState === 1) s.ws.send(bytes(p, n));
    },
    close(id) {
      if (shown.delete(id)) return display.close(id);
      const s = socks.get(id);
      socks.delete(id);
      if (s) { s.done = true; try { s.ws.close(); } catch (_) { /* déjà fermée */ } }
    },
  };
}
