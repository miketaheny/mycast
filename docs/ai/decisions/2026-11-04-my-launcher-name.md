# My Launcher identity

The user requested renaming the launcher to My Launcher, removing the old Pensiv Launcher
installation and permission grants while preserving settings. My Launcher uses the original
launcher icon, product name, UI strings, permission descriptions and Siri labels. Bundle IDs
remain `com.mycast.app` / `com.mycast.app.dev`, preserving current settings, library paths and
Keychain service identities. The separate Pensiv recording app and its permissions are untouched.
This supersedes the launcher's Pensiv naming decision; the vector Pensiv logo belongs in the
separate `~/Vault/pensiv` recording project.

Installation backs up current preferences/data and replaces only the launcher app. Targeted
`tccutil reset All` calls retire the launcher's old privacy grants. These OS permissions are
independent of application settings and must be granted afresh when required by My Launcher.
