---
name: investigate
description: Investigate an issue without changing anything. Report possible solutions and any existing library API built for the problem. Use when the user says "investigate", "look into", or asks what their options are for a problem.
---

# Investigate

Investigate the issue at hand. **This is read-only.** Don't edit files, create branches, install packages, or run anything that changes state. Read code, search, check docs, and run read-only commands only.

## What to do

1. Understand the problem: reproduce it from the code, the error, or what the user described.
2. Find the root cause, or the most likely causes if you can't pin it down.
3. Check whether the libraries already in use (look at `package.json`, `.csproj`, etc.) ship an API designed for this exact problem. Check the installed version's types or source and the official docs, not memory alone.

## What to report

- Keep it short and conversational.
- Be brief. 

### Possible solutions
- List each option with a sentence on how it works and its tradeoffs.
- Point to the relevant files as `path:line`.
- Say which one you'd pick and why.

### Existing library API
- Name the library, the API (component, prop, hook, method, option), and the version it's available in.
- Show a minimal usage snippet and link to the docs.
- Confirm it exists in the version the project has installed. If it needs an upgrade, say so.
- If nothing fits, say that plainly instead of stretching to make something fit.

Stop after the report. Don't implement anything until the user asks.
