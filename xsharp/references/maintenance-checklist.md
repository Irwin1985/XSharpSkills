# X# skill maintenance checklist

When updating this skill:

- Preserve valid `SKILL.md` frontmatter (`name: xsharp` and concise `description`) and verify all relative links and heading anchors.
- Keep `SKILL.md` as a concise router with essential day-1 guardrails; put topic depth in focused `references/*.md` guides, avoid fragmenting small overlapping topics into separate files, and ensure every reference file is linked from `SKILL.md`.
- Keep every guide **self-contained** and promote a **pure-X#** project experience (keep C# interop cleanly at the `<ProjectReference>` boundary rather than mixing `.cs` files into `.xsproj`). Teach syntax, options, and semantics directly so agents with zero prior X# knowledge and no local X# source checkout can work reliably.
- Label dialect-specific syntax and record relevant project settings (`Dialect`, `AZ`, `AllowDot`, `ModernSyntax`, `Nullable`, TFM) whenever they affect examples.
- Compile and run changed examples with the installed `.NET` / X# toolchain when available (in a temporary scratch location outside the skill folder), and clearly distinguish compilation checks from runtime checks.
- Keep C#-to-X# pitfalls and "not in X# syntax" guardrails synchronized with the active X# compiler grammar (`XSharp.g4`) and syntax transformer.
- For runtime claims, distinguish implementation evidence from runtime tests, and never claim repository-local paths, packages, or templates exist in every environment.
- Do not install this skill or modify the read-only X# reference checkout during maintenance.

Use [source-evidence-index.md](source-evidence-index.md) to locate evidence and [the Agent Skills specification](https://agentskills.io/specification) to verify required skill structure.
