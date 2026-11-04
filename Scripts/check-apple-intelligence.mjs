#!/usr/bin/env node
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { existsSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';

const args = process.argv.slice(2);
const modeIndex = args.indexOf('--mode');
const mode = modeIndex === -1 ? 'all' : args.splice(modeIndex, 2)[1];
const modes = new Set(['signing', 'pcc', 'siri', 'all']);
if (args.length !== 1 || !modes.has(mode)) {
  console.error('Usage: node Scripts/check-apple-intelligence.mjs <Mycast.app> [--mode signing|pcc|siri|all]');
  process.exit(2);
}

const app = resolve(args[0]);
const problems = [];
const check = (condition, message) => {
  console.log(`${condition ? 'PASS' : 'FAIL'} ${message}`);
  if (!condition) problems.push(message);
};
const command = (program, arguments_, input) => {
  const result = spawnSync(program, arguments_, { input, encoding: 'utf8' });
  if (result.error || result.status !== 0) throw new Error(`${program} failed`);
  return result.stdout;
};
const property = (data, key, format = 'raw') =>
  command('/usr/bin/plutil', ['-extract', key, format, '-o', '-', '-'], data).trim();
const atLeast = (value, required) => {
  const version = value.split('.').map(Number);
  return required.every((part, index) =>
    version.slice(0, index).some((number, offset) => number > required[offset])
      || (version[index] ?? 0) >= part);
};

try {
  check(existsSync(join(app, 'Contents/Info.plist')), 'Application bundle exists');
  if (problems.length) process.exit(1);
  const info = readFileSync(join(app, 'Contents/Info.plist'));
  const identifier = property(info, 'CFBundleIdentifier');
  check(identifier === 'com.mycast.app.dev', 'Mycast development bundle identifier');

  const signature = spawnSync('/usr/bin/codesign', ['-d', '--verbose=4', app], { encoding: 'utf8' });
  const details = signature.stderr;
  const team = details.match(/^TeamIdentifier=(.+)$/m)?.[1];
  check(signature.status === 0 && /^Authority=Apple Development:/m.test(details), 'Apple development signature');
  check(Boolean(team && team !== 'not set'), 'Signing team is present');
  const verified = spawnSync('/usr/bin/codesign', ['--verify', '--deep', '--strict', app], { encoding: 'utf8' });
  check(verified.status === 0, 'Application and nested code signatures verify');

  const profilePath = join(app, 'Contents/embedded.provisionprofile');
  check(existsSync(profilePath), 'Development profile is embedded');
  let profileEntitlements = {};
  if (existsSync(profilePath)) {
    const profile = command('/usr/bin/security', ['cms', '-D', '-i', profilePath]);
    profileEntitlements = JSON.parse(property(profile, 'Entitlements', 'json'));
    check(profileEntitlements['com.apple.application-identifier'] === `${team}.${identifier}`,
      'Profile matches the signed team and bundle identifier');
    check(new Date(property(profile, 'ExpirationDate')).getTime() > Date.now(), 'Profile has not expired');
    const hardware = JSON.parse(command('/usr/sbin/system_profiler', ['SPHardwareDataType', '-json']));
    const device = hardware.SPHardwareDataType[0].provisioning_UDID;
    const devices = JSON.parse(property(profile, 'ProvisionedDevices', 'json'));
    check(Boolean(device) && devices.includes(device), 'Profile includes this Mac');

    const scratch = mkdtempSync(join(tmpdir(), 'mycast-signature-'));
    try {
      command('/usr/bin/codesign', ['-d', `--extract-certificates=${scratch}/certificate`, app]);
      const leaf = createHash('sha256').update(readFileSync(join(scratch, 'certificate0'))).digest('hex');
      const certificates = property(profile, 'DeveloperCertificates', 'xml1');
      const allowed = [...certificates.matchAll(/<data>([\s\S]*?)<\/data>/g)]
        .map(match => createHash('sha256').update(Buffer.from(match[1], 'base64')).digest('hex'));
      check(allowed.includes(leaf), 'Signing certificate is included in the profile');
    } finally {
      rmSync(scratch, { recursive: true, force: true });
    }
  }

  const sdk = command('/usr/bin/xcrun', ['--sdk', 'macosx', '--show-sdk-version']).trim();
  const system = command('/usr/bin/sw_vers', ['-productVersion']).trim();
  console.log(`SDK ${sdk}; macOS ${system}`);
  if (mode === 'pcc' || mode === 'all') {
    check(atLeast(sdk, [27, 0]) && atLeast(system, [27, 0]), 'PCC SDK and runtime are macOS 27 or later');
    check(profileEntitlements['com.apple.developer.private-cloud-compute'] === true,
      'Provisioning profile grants Private Cloud Compute');
    let signedEntitlements = {};
    try {
      const data = command('/usr/bin/codesign', ['-d', '--entitlements', '-', '--xml', app]);
      signedEntitlements = JSON.parse(command('/usr/bin/plutil', ['-convert', 'json', '-o', '-', '-'], data));
    } catch {}
    check(signedEntitlements['com.apple.developer.private-cloud-compute'] === true,
      'Application signature requests Private Cloud Compute');
  }
  if (mode === 'siri' || mode === 'all') {
    check(atLeast(sdk, [27, 3]), 'Siri AI preview SDK is macOS 27.3 or later');
    let builtSDK;
    try { builtSDK = property(info, 'DTSDKName').match(/^macosx(\d+(?:\.\d+)*)$/)?.[1]; } catch {}
    check(Boolean(builtSDK && atLeast(builtSDK, [27, 3])),
      'Application was built with the macOS 27.3 SDK or later');
    check(atLeast(system, [27, 3]), 'Siri AI preview runtime is macOS 27.3 or later');
  }
} catch (error) {
  check(false, error.message);
}

console.log('This checks prerequisites only; live Siri and synthetic PCC acceptance remain separate.');
process.exitCode = problems.length ? 1 : 0;
