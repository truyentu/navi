'use strict';

var test = require('node:test');
var assert = require('node:assert/strict');
var fs = require('node:fs');
var path = require('node:path');
var cp = require('node:child_process');

var DIST_DIR = path.join(__dirname, '..', 'dist');

function inspectRpkZip(rpkPath) {
  var py = [
    'import json, sys, zipfile',
    'with zipfile.ZipFile(sys.argv[1]) as z:',
    '    names = sorted(z.namelist())',
    '    m = json.loads(z.read("manifest.json").decode("utf-8"))',
    '    jsc = z.read("pages/index/index.jsc")',
    '    out = {',
    '        "names": names,',
    '        "package": m["package"],',
    '        "designWidth": m["config"]["designWidth"],',
    '        "deviceTypeList": m["deviceTypeList"],',
    '        "permissions": m["permissions"],',
    '        "jscLen": len(jsc),',
    '        "hasProLabel": b"Band 9 Pro" in jsc,',
    '        "hasCapClass": b"map-img-cap" in jsc,',
    '        "hasProClass": b"map-img-pro" in jsc',
    '    }',
    '    print(json.dumps(out))'
  ].join('\n');
  var raw = cp.execFileSync('python', ['-c', py, rpkPath], { encoding: 'utf8' });
  return JSON.parse(raw);
}

test('capsule.rpk and band-pro.rpk are valid JSC-compiled signed RPK packages with distinct target builds', function () {
  var capPath = path.join(DIST_DIR, 'capsule.rpk');
  var proPath = path.join(DIST_DIR, 'band-pro.rpk');
  assert.ok(fs.existsSync(capPath), 'Missing dist/capsule.rpk');
  assert.ok(fs.existsSync(proPath), 'Missing dist/band-pro.rpk');

  var cap = inspectRpkZip(capPath);
  var pro = inspectRpkZip(proPath);

  // Both must have JSC bytecode (--enable-jsc) and CERT signature, no raw app.js/index.js
  [cap, pro].forEach(function (pkg) {
    assert.ok(pkg.names.indexOf('app.jsc') >= 0, 'Missing app.jsc');
    assert.ok(pkg.names.indexOf('pages/index/index.jsc') >= 0, 'Missing pages/index/index.jsc');
    assert.ok(pkg.names.indexOf('META-INF/CERT') >= 0, 'Missing META-INF/CERT');
    assert.equal(pkg.names.indexOf('app.js'), -1, 'Plain app.js must be replaced by app.jsc');
    assert.deepEqual(pkg.deviceTypeList, ['watch']);
    assert.equal(pkg.permissions.some(function (p) { return p.name === 'hapjs.permission.DEVICE_INFO'; }), true);
  });

  // Target-specific manifests & conditional compilation verification (template + script + style)
  assert.equal(cap.designWidth, 192);
  assert.equal(pro.designWidth, 336);
  assert.equal(cap.hasProLabel, false);
  assert.equal(pro.hasProLabel, true);
  assert.equal(cap.hasCapClass, true);
  assert.equal(cap.hasProClass, false);
  assert.equal(pro.hasProClass, true);
  assert.equal(pro.hasCapClass, false);
});
