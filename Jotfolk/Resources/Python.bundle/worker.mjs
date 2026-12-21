import { loadPyodide } from './pyodide.mjs';
const base = new URL('./', import.meta.url).href;
const now = () => performance.now();
// The page's rules keep the network shut; this only makes asking for it fail at once, with words.
const reach = self.fetch.bind(self);
self.fetch = (what, how) => new URL(what && what.url || what, base).href.startsWith(base) ? reach(what, how) : Promise.reject(new TypeError('jotfolk-offline'));
let began = now();
const booted = (async () => {
  const py = await loadPyodide({ indexURL: base, packageBaseUrl: base, checkIntegrity: false, stdout: () => {}, stderr: () => {} });
  py.FS.writeFile('/home/pyodide/jotfolk_note.py', await (await fetch(base + 'jotfolk_note.py')).text());
  const note = py.pyimport('jotfolk_note');
  return { py, note, took: now() - began };
})();
let line = Promise.resolve();
onmessage = (m) => { line = line.then(() => run(m.data)); };
async function run(job) {
  try {
    const { py, note, took } = await booted;
    const from = now();
    const needs = note.needs(job).toJs();
    if (needs.length) await py.loadPackage(needs, { messageCallback: () => {}, errorCallback: () => {} });
    note.prepare(job);
    const ready = now();
    postMessage({ ready: true });
    const text = await note.run(job);
    console.log('python boot ' + Math.round(took) + ' packages ' + Math.round(ready - from) + ' run ' + Math.round(now() - ready));
    postMessage({ end: text, times: [took, ready - from, now() - ready] });
  } catch (e) { postMessage({ end: 'error:' + (e && e.message || e) }); }
}
