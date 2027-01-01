## Summary

One or two sentences describing the change and why it belongs in the repository.

## Related issues

Closes #<!-- issue number -->.

## Changes

- What changed, at the level a reviewer needs to understand the diff.
- Note migrations, compatibility, configuration or data changes.
- Call out any behavior that intentionally did not change.

## Verification

List the checks actually run after the final edit, with results. Include exact commands for Dafny proofs, compiler checks, native Elixir execution, Mix integration or measurements. State anything not run and why.

- [ ] Unit/integration tests (`nix flake check --print-build-logs`):
- [ ] Static/compiler checks (.NET build and Elixir warnings-as-errors):
- [ ] Dafny proof and audit checks when source models or compilation policy changed:
- [ ] Native Elixir/Mix verification when generated code or linking changed:

## Evidence

Links to failed-before/passed-after checks, generated-program results, relevant logs or measurements. Separate observed results from inferences; source verification is not proof of compiler correctness.

## Risks and rollback

Known limitations, trust-boundary changes, security/privacy/data impact, compatibility or rollout considerations, and how to revert safely.

## Screenshots / recordings

For user-visible changes, include before/after images or a short recording. Remove this section when not applicable.

## Checklist

- [ ] Tests and checks above reflect the final head of this branch.
- [ ] Documentation, source contracts and language-support guides are updated where affected.
- [ ] No credentials, private data, generated artifacts or unrelated changes are included.
- [ ] Commit history is signed and uses conventional commit subjects.
