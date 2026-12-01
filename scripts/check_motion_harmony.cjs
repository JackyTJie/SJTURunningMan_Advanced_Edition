// Host-side conformance only. Hvigor must additionally validate actual ArkTS restrictions.
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const Module = require('node:module');
const assert = require('node:assert/strict');
const candidates = [process.env.TYPESCRIPT_PATH,
  path.resolve(__dirname, '../desktop/node_modules/typescript'),
  '/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor/node_modules/typescript'];
const ts = candidates.filter(Boolean).map(p => { try {return require(p);} catch {return null;} }).find(Boolean);
if (!ts) throw new Error('Set TYPESCRIPT_PATH to an installed TypeScript package');
const root = path.resolve(__dirname, '../apps/harmonyos/entry/src/main/ets');
const originalLoad = Module._load;
Module._load = function (name, parent, main) {
  // No platform file APIs are called during simulation; use the real GpsUtil math.
  if (name.startsWith('@kit.')) return {};
  return originalLoad(name, parent, main);
};
require.extensions['.ets'] = (mod, name) => {
  const code = ts.transpileModule(fs.readFileSync(name, 'utf8'), {
    compilerOptions: {target:ts.ScriptTarget.ES2020, module:ts.ModuleKind.CommonJS}
  }).outputText;
  mod._compile(code, name);
};
const {DataGenerator} = require(path.join(root, 'service/DataGenerator.ets'));
const {GpsPoint} = require(path.join(root, 'model/RouteInfo.ets'));
const {PointRules} = require(path.join(root, 'viewmodel/TaskModels.ets'));
(async () => {
  const fixture = JSON.parse(fs.readFileSync(process.argv[2] || path.resolve(__dirname, '../tests/fixtures/motion-v2.json')));
  for (const expected of fixture.expected) {
    const result = await DataGenerator.generate(fixture.route.map(p => new GpsPoint(...p)), 'offline-test',
      fixture.target_m, fixture.start_ms, 3, new PointRules(9,fixture.spmin,fixture.spmax),true,()=>{},expected.seed);
    const tracks = result.payload[0].tracks;
    const points=[];
    for (const track of tracks) {
      if (points.length) assert.deepEqual(points.at(-1),track.points[0]);
      for (const p of track.points) if (points.at(-1)?.locatetime!==p.locatetime) points.push(p);
    }
    const text=points.map(p => `${p.latLng.longitude.toFixed(7)},${p.latLng.latitude.toFixed(7)},${p.locatetime},${p.step}\n`).join('');
    assert.equal(crypto.createHash('sha256').update(text).digest('hex'),expected.fingerprint_sha256);
    assert.equal(points.length,expected.point_count);
    assert.equal(tracks.length,expected.track_count);
    assert.equal(result.payload[0].spavg,expected.spavg);
    assert.ok(Math.abs(result.distanceM-expected.distance_m)<1e-5);
    assert.ok(tracks.filter(t=>t.status==='normal').reduce((d,t)=>d+t.distance-0.01,0)>=fixture.target_m);
    console.log(`Harmony seed ${expected.seed}: complete point stream and aggregates match`);
  }
})().catch(error => {console.error(error);process.exitCode=1;});
