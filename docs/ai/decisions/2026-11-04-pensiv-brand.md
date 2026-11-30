# Pensiv launcher branding

The user requested renaming and rebranding Mycast to Pensiv on November 4, 2026.
The app product, icon, menu mark, visible strings, Siri action titles, permission prompts,
and direct-download installer use Pensiv. The user subsequently requested an original Harry Potter inspired logo. The final artwork is
a magical memory basin with a P-shaped ribbon, documented in [brand assets](../../brand/README.md).

Bundle IDs remain `com.mycast.app` and `com.mycast.app.dev` to preserve local data,
permissions, signing profiles and intent identities. This launcher is separate from the
existing Pensiv recording application: do not overwrite that installed app without an
explicit installation request. The source repository, Tinycast project/scheme, helper
executable names, persisted backup format, URL schemes and upstream license attribution
retain their established identities. No migration of stored user content is required.

Use `Scripts/build-dmg.sh` for a Developer ID signed Apple Silicon installer. Set
`NOTARY_PROFILE` to an existing Keychain notarization profile to submit and staple it.

Validation on November 4: Debug compilation and localization extraction passed, all eight
translations passed the catalog checker, and the lint script passed. The 122-harness run
passed 120 initially; the two expectations naming the old brand were updated and both
focused rechecks passed (onboarding required a second isolated focus-sensitive run).
The compiled native app icon was rendered and visually inspected. Release packaging uses
the existing T2 Developer ID identity; notarization results belong to each generated artifact.

The user subsequently corrected the visual direction to a flat, dynamic and expressive vector,
closer to the original launcher mark. `docs/brand/pensiv-mark.svg` is the final master and replaces
the generated raster concept in the app icon. The menu-bar asset uses the same vector geometry.
