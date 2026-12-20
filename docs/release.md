# Releases

Push a tag like `v0.3.0`. CI builds Android, Windows and Linux and publishes them as a GitHub Release. Versions come from git only.

No computer at hand? Publish the release on GitHub with a new tag like `v0.3.0` on `main`. CI builds the files and adds them to it, keeping your text.

The files have no version in their names, so the README's download links always point at the latest release.

## Android signing key (once)
Android updates an app only with the same key. Back it up outside the repo: if it is lost, every phone must reinstall.
```sh
keytool -genkeypair -v -keystore ~/boom-brick-release.keystore -alias boom-brick \
  -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=Boom Brick"
gh secret set ANDROID_KEYSTORE_BASE64 < <(base64 -w0 ~/boom-brick-release.keystore)
gh secret set ANDROID_KEYSTORE_ALIAS --body boom-brick
gh secret set ANDROID_KEYSTORE_PASSWORD
```
