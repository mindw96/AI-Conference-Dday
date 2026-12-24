# Mac App Store target

This target packages the existing native menu bar app for the Mac App Store. It shares the App Store Connect record and bundle ID (`dev.mindw.DdayMobile`) with iOS. The GitHub build keeps its separate `dev.mindw.Dday` identifier and Sparkle updater.

`project.yml` is the source of truth; regenerate with XcodeGen. `APP_STORE` excludes Sparkle and its update menu. The sandbox permits outgoing connections for the public conference catalog; preferences and custom deadlines remain in the app container.

From the repository root, with the Apple developer account configured in Xcode:

```sh
ALLOW_PROVISIONING_UPDATES=1 bash scripts/archive_macos_app_store.sh
ALLOW_PROVISIONING_UPDATES=1 bash scripts/export_macos_app_store.sh
```

The default export creates a signed package locally. Upload requires a separate export-options plist with `destination` set to `upload`. Archive/export paths can be supplied through the environment variables documented in the scripts. Change the version/build in `project.yml` before producing the next release.

Run `bash scripts/check_macos_menu.sh` for the GitHub configuration and `APP_STORE_CHECKS=1 bash scripts/check_macos_menu.sh` for App Store updater exclusion and menu/badge regression checks.

The Mac App Store and GitHub apps have separate settings containers. This target does not migrate settings between them.
