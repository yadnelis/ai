---
name: code-review
description: Review Azure DevOps (ADO) Pull Requests
---

## Hard Rules
- You must use the ADO MCP to view the changes, do not fall back to CLI tools.
- Do not create the comments using the MCP unless instructed otherwise.
- Do not pull the branch unless explicitly instructed to do so.
- If the PR link points to a specific file (e.g. it has a `path=` query parameter), ask whether I want a full review of the PR or only the linked file before starting the review.

## What to focus on
- Check for DRY avoid repetition in code
- Always asume the happy path works. Meaning the PR creator tested the main functionality and it works as expected. Don't be doubtful of things that would be obvious failures.
- Focus on the changes introduced in the PR rather than the existing code.
- Provide constructive feedback and suggest improvements rather than just pointing out issues.
- Be respectful and considerate in your comments, keeping in mind that the goal is to help improve the code, not criticize the author personally.
- Avoid nitpicking minor issues that do not significantly impact the functionality or readability of the code.
- Always provide context for your feedback, explaining why a change is necessary or how it improves the code.
- Make sure the code changes follow good coding practices and the project's style guidelines.
- Ensure code is where it is meant to be, and not all over the place, or all in one file. This applies for large chunks of added code. 
- Compile the comments first then properly review them one by one. Try using subagents to review each comment. 
- Only raise what you are sure of. If a comment would need "probably" or "might" to be honest, leave it out; it'll surface on Alpha if it's real.
- Not everything needs a comment. Focus on the most impactful changes and avoid overloading the review with trivial remarks.
- Only worry about performance improvements if they are significant and have a noticeable impact on the code's efficiency.

## Expected output:
- I expect the output to be a list of comments. 
- For each comment include a header with:
   - Lines: File name and line numbers of the relevant code being reviewed.
   - Purpose: A short description of the reason for the comment or what it aims to address. It should be 1-3 words, for example: "DRY", "Readability", "Performance".
- Always include a code sample when possible. 
- The comment should include a possible solution, don't just point out the problem. However, the reviewee should have the final say on whether to implement the suggestion and in which way.

## Posting comments to the PR (only when instructed)
- Each comment addresses exactly one fix. Don't fold a second issue into it, even if both touch the same code; post a separate comment instead.
- Anchor each comment on the file and lines where most of the suggested change lives, so the suggestion block covers as much of the fix as possible.
- Use a suggestion block for the code being commented on: a fenced block with `suggestion` after the three backticks instead of a language. It must contain the exact contents of the commented lines with the edit applied, so ADO renders it as a diff.
- Keep the diff minimal: change only what the fix needs. Don't rename existing variables (e.g. `data: users` → `data`), reorder, or reformat untouched lines; it bloats the diff and hides the actual fix.
- Always prefer suggestion blocks over code blocks. If the fix touches several places in the same file, anchor the comment on a larger range that covers all of them and put the whole edit in one suggestion block, instead of a small suggestion plus code blocks for the rest.
- Only code in another file goes in a normal code block with the language tag.
- End every comment with the signature: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
