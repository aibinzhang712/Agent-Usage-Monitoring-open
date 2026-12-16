## Summary / 改动说明

<!-- Describe what this PR changes and why. -->

## Verification / 验证记录

- [ ] `./Tests/check_usage_overview.command` passed
- [ ] `python3 Tests/session_monitor_runtime.py` passed (if session monitoring touched)
- [ ] `./package-app.command` + `python3 Tests/packaged_app.py` passed (if packaging/resources/startup touched)
- [ ] `git diff --check` clean

## Privacy & Compatibility Checklist / 隐私与兼容自检

- [ ] No real cookies, tokens, VPN subscription URLs, or personal `/Users/...` paths included
- [ ] Existing Bundle ID, state path, and CLI contracts remain compatible (or breaking change is documented)
- [ ] Documentation / `CHANGELOG.md` updated if user-facing behavior changed
