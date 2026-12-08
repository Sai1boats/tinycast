#!/usr/bin/env node
// Reject AppKit test harnesses that can promote a bare CLI binary into the macOS Dock.
const fs = require("node:fs");
const path = require("node:path");

const testsDir = path.join(__dirname, "..", "Tests");
const issues = [];

for (const name of fs.readdirSync(testsDir).sort()) {
  if (!name.endsWith(".swift")) continue;
  const full = path.join(testsDir, name);
  const src = fs.readFileSync(full, "utf8");
  const usesApp = /\bNSApplication\.shared\b|\bNSApp\./.test(src);
  if (!usesApp) continue;

  const setsRegular = /\.setActivationPolicy\(\s*\.regular\s*\)/.test(src);
  const setsProhibited = /\.setActivationPolicy\(\s*\.prohibited\s*\)/.test(src);
  const setsAccessory = /\.setActivationPolicy\(\s*\.accessory\s*\)/.test(src);
  const usesBareActivationPolicy = /\bActivationPolicy\s*\(\s*\)/.test(src);

  if (setsRegular) {
    issues.push(`Tests/${name}: calls setActivationPolicy(.regular) — leaves exec icons in Dock`);
  }
  if (!setsProhibited && !setsAccessory) {
    issues.push(
      `Tests/${name}: touches NSApplication/NSApp without calling setActivationPolicy(.prohibited)`
    );
  }
  if (usesBareActivationPolicy && !setsProhibited) {
    issues.push(
      `Tests/${name}: uses ActivationPolicy() without .prohibited; inject a setPolicy closure or set .prohibited`
    );
  }
}

if (issues.length > 0) {
  console.error(`✗ ${issues.length} test activation-policy problem(s):`);
  for (const issue of issues) console.error(`  ${issue}`);
  process.exit(1);
}
