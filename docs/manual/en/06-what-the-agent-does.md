# 6. What the agent does in your project

In Agent mode, the AI acts on the open project through Aefos's internal **MCP server**,
which exposes the IDE's capabilities as **tools**. You don't need to memorize any of
this — the agent uses the tools on its own — but it helps to know what it can do.

## What it can do

| Area | Examples of what the agent does |
|------|---------------------------------|
| **Code** | Read, insert, replace, and edit unit snippets |
| **Build & Run** | Compile, run **with the debugger**, stop execution, view compiler errors |
| **Git** | Status, log, current branch |
| **Project** | Project tree, units, packages, search paths |
| **Form Designer (live)** | Add/remove components on the open form, set properties, create event handlers |
| **Refactor** | Rename, scaffolding |
| **New projects** | Create a project from a **template** (Console, VCL, FMX, Library, Package, DUnitX) |
| **Feedback** | Propose an Aefos bug/suggestion (with your consent) |

> All changes go through **consent + before/after review + audit** (see
> [Using the Chat](05-using-the-chat.md)).

## The Design ↔ Code "magic"

Delphi's big differentiator is having **Design** (Form Designer) **and** **Code** (the
editor). Aefos respects that automatically:

- When the agent makes a **design change** (e.g. adding a button), the IDE **flips to
  Design** and you see the component appear instantly.
- When it makes a **code change** (e.g. inserting a method), the IDE **flips to Code**.
- **Read** actions (read design/code, build, git, search) **do not** move your view.

The result is a fluid sequence: you ask for a component and *watch* the IDE flip to
Design; ask for code and *watch* it flip to Code.

## The "live" designer

Form reads and changes operate on the **live designer** — not the stale `.dfm` on
disk. So what the agent reads and changes is exactly what you see on screen.

### Create an event handler in one step

The agent can create an event handler **atomically** with `AddEventHandler` — it
creates the method in the correct section of the form **and** wires the event in the
`.dfm` in a single step, exactly like the designer's double-click.

## Full build → run → stop control

From the Chat, the agent can save everything, clean, compile, **run with the
debugger**, and **stop** the application — a complete cycle without you leaving the
conversation.

## Create projects from templates

The agent can create a **new project from a template** — or you can, from the Chat's
**New Project** picker. There are six built-in templates:

| Template | What it generates |
|----------|-------------------|
| **Console** | Minimal console app (VCL-free) |
| **VCL** | VCL application with a main form |
| **FMX** | FireMonkey (cross-platform) application with a main form |
| **Library** | DLL exporting a sample function |
| **Package** | Runtime package (`requires rtl`) with one unit |
| **DUnitX** | DUnitX test project **ready to run** — runner + a sample `[TestFixture]` |

Each template renders the name you choose, ships a clean `.dproj`, and gets a **fresh
project GUID** (two projects from the same template never collide). Templates live in
`%APPDATA%\Aefos\templates` — see [Configuration](09-configuration.md) to add your own.

## Report an Aefos issue

If the agent runs into something that looks like an Aefos defect, it can **propose** a
bug/suggestion — **it never files the issue itself**. It opens an **editable window**
with its text pre-filled and the environment details (Aefos/IDE/OS versions) attached;
clicking **Send** opens a **pre-filled** GitHub new-issue page for you to review and
submit.

> This feature is **off by default**. Turn it on in **Tools → Options → Aefos →
> AI Flow → Issue reporting** when you want to send feedback (see
> [Configuration](09-configuration.md)).

## Inline code completion (ghost text)

Put the cursor at the **end of a line** and press **Ctrl+Alt+Space**. The code the
AI would write appears **in grey, right where you are**, as a whole block:

- **Tab** accepts it — the block goes in as one undo step, with its own
  indentation, exactly as shown.
- **Esc** dismisses it. So does moving the cursor.
- **Nothing is written to your file until you accept.** The suggestion is
  *painted* over the lines below the cursor, never inserted — a file you only
  looked at is never marked as modified. The borrowed lines are tinted and ruled
  off so you can see they are a preview; your code comes straight back.

It asks **whichever AI CLI you already configured** for the chat, so it works
without any extra setup. Expect a few seconds. If you also run a local
fill-in-the-middle model (Ollama), point the chat's Ollama model at it and the
answer arrives in about a second and a half.

When it has nothing to offer, it says so (`nothing to suggest here`) instead of
leaving you looking at a screen that is indistinguishable from a broken key.

**It deliberately does nothing** when the cursor is in the middle of a line —
there would be nowhere to draw without covering your own code — or when you have
text selected, because **Tab** there means *indent block* and that key is not
ours to take.

> Turn it off, or change the key, in **Tools → Options → Aefos → AI Flow →
> Inline code completion**. Off means off: the painter and the keys are removed
> from the IDE entirely, so it costs you nothing.

➡️ Next: [Using the Terminal](07-using-the-terminal.md)
