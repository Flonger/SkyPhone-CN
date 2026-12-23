<!-- Modified by the SkyPhone CN project for the public 113 release. -->
# Public source and build checklist

Updated for SkyPhone CN from the upstream release procedure. The public workflow is a manual unsigned build. Keep deployment credentials outside the repository.

## Before publishing a source revision

1. Confirm the app, Live Activity and keyboard agree on the version and build number. Review the [changelog](../CHANGELOG.md) and document the upstream revision.
2. Retain [LICENSE](../LICENSE), [NOTICE](../NOTICE), [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) and the dependency license files. Keep prominent modification notices in changed upstream files. Use only visual assets cleared for distribution.
3. Exclude local signing settings, pairing records, credentials, device logs, generated projects, package archives and caches. Review any editable endpoints and optional telemetry configuration.
4. Run the [external build](setup.md#build-from-source) from a clean source checkout with Xcode 27. The source tree is the repository root. The generated copy belongs outside it.
5. Check the unsigned package for the main executable and both extension executables. Confirm the embedded VPN extension is absent and the keyboard does not request Full Access.

## Manual CI

Review the workflow in your own fork, select it in **Actions** and choose **Run workflow**. Check the selected branch and runner usage. Download the artifacts from a successful run. Never supply an Apple password or signing certificate to this workflow.

## Device validation

Sign locally with matching profiles and [keyboard App Group entitlements](setup.md#enable-chinese-keyboard-sharing). Test the local route, pairing, microphone, keyboard and a non-sensitive [first session](demo.md) separately. Report build checks and device checks separately. A successful compilation alone cannot verify service access, an external VPN route, or the behavior of another app.
