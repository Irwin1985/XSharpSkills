# Maintaining the X# skill

These instructions apply when editing this skill and its references.

## Purpose and boundaries

- Keep the skill useful to agents writing, understanding, porting, and debugging X# application code.
- Keep compiler/runtime repository contribution guidance outside this skill's scope; direct those tasks to the repository's contributor instructions.
- Treat `C:\Projects\Xsharp-CS12` as a read-only evidence source when available. Do not edit it as part of skill maintenance.
- Do not install this skill or add it to the current agent instance. The user maintains the skill in this folder.
- Keep application build guidance focused on SDK-style .NET projects and the `dotnet` CLI. Do not add Visual Studio build workflows.

## Evidence and accuracy

- Inspect the target project's `.xsproj`, dialect, target framework, compiler options, references, and nearby source before documenting behavior as generally applicable.
- Ground syntax claims in parser/compiler tests and working samples. Ground runtime claims in the implementation and relevant runtime tests. A grammar rule alone does not establish runtime semantics.
- Label dialect-specific syntax and behavior. Record relevant test project settings when they affect examples, such as dialect or array indexing options.
- Do not imply complete compatibility from parsing or compilation. Call out meaningful project, framework, provider, platform, or native-library requirements.
- Prefer short, representative examples over copied manual content or exhaustive API inventories. Verify changed examples with the installed X# toolchain when practical, and state limits when that is unavailable.
- Use `references/source-evidence-index.md` to locate source, samples, tests, and public documentation. Re-search the current checkout if a referenced path has moved.

## Organization and maintenance

- Keep `SKILL.md` concise and use it to route agents to focused references. Put substantial topic-specific detail in `references/` and link it from the router.
- Before adding a reference, check whether an existing guide is the better home. Avoid duplicating guidance; update links and the grammar coverage index when adding or moving a topic.
- Preserve the skill name and valid Agent Skills frontmatter. Keep links relative within the skill, except for intentional links to authoritative external documentation.
- Do not claim that repository-local paths, packages, templates, or installed tooling exist in every user's environment. Explain how to discover available project templates and dependencies.
- Run a lightweight metadata and relative-link check after edits. Build or compile examples when their behavior changed and the toolchain is available; do not imply a build validates runtime behavior.
- Update `references/maintenance-checklist.md` or the source evidence index when the maintenance workflow or evidence layout changes.
