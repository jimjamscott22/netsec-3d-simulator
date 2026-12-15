# R.4 Web demo on GitHub Pages

The owner chose GitHub Pages over itch.io (SPEC §11). The demo will live at
<https://jimjamscott22.github.io/netsec-3d-simulator/>.

## How it deploys

`.github/workflows/release.yml` has a `pages` job after `build`:

- **A stable version tag** (`v1.0.0`) deploys the web build to Pages, as well as
  making the GitHub release.
- **A pre-release tag** (`v1.0.0-rc.2`) makes its release but leaves the demo
  alone, so the public page only moves on stable versions.
- **A manual run** (Actions > Release > Run workflow) deploys only when
  "Deploy the web demo to GitHub Pages" is ticked. Use it to publish the demo
  before the first stable tag, or to redeploy.
- Pull requests and other runs never deploy.

The deployed files are the `build/web/` folder that passed
`tools/web_smoke.js` in the same run, uploaded with
`actions/upload-pages-artifact` and published with `actions/deploy-pages`. Only
the `pages` job gets `pages: write` and `id-token: write`; the rest of the
workflow keeps `contents: read`.

The web preset is single-threaded (see `r1_exports.md`), so it needs no
cross-origin isolation headers, which Pages can't send.

## One-time setup (owner, in the repository settings)

1. **Settings > Pages > Build and deployment > Source: GitHub Actions.** Until
   this is set, the `pages` job fails with a "Not Found" error from
   `deploy-pages`.
2. **Settings > Environments > github-pages > Deployment branches and tags:**
   turning Pages on creates this environment and allows only the default branch.
   Add a tag rule for `v*`, or tag pushes are refused with "Tag ... is not
   allowed to deploy to github-pages due to environment protection rules".
   Manual runs from `main` work without this step.

## Checked here (December 15, 2026)

- Exported the web build with `tools/export_all.sh Web` (Godot 4.7.2) and served
  it from a sub-folder, `http://127.0.0.1:8061/netsec-3d-simulator/`, the same
  shape as a Pages project site. `tools/web_smoke.js` passed in Chromium: boot in
  about 2 s, mission 1 listed with Start focused, briefing card, room drawn,
  no console errors. The export uses relative paths, so the sub-folder needs no
  change to the preset.
- The largest file is `index.wasm` at 40 MB, under Pages' 100 MB file limit;
  the whole site is about 55 MB.
- The workflow's deploy decision was run as a script for each trigger: stable
  tag deploys, pre-release tag doesn't, manual run follows the checkbox, a pull
  request doesn't. `tests/tools/test_release_workflow.gd` pins it.

## Still open

The deploy itself only runs on GitHub. R.4 stays unticked until the owner has
done the setup above and a run has put the demo live at the URL above.
