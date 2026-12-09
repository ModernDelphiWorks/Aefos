# Aefos AI — Additional Permissions

**Version 1.1**

Aefos AI is free software: you can redistribute it and/or modify it under the
terms of the **GNU General Public License, version 3**, as published by the Free
Software Foundation. The full text of that licence is in [`LICENSE`](LICENSE).

**Sections 1, 2 and 3** of this file grant **additional permissions** under
**section 7 of the GNU General Public License version 3**. They *widen* what you
may do; they never narrow it. If anything in them were ever read as restricting a
right the GPL gives you, the GPL wins and that reading is void.

**Section 4** is the one clause here that asks something of you instead of
granting: attribution, as **GPLv3 section 7(b)** expressly permits a licence to
require. It is the only requirement in this file, and it is deliberately small.

So the shape of this licence is: **the GPL, plus three freedoms it does not give
you by itself, plus a credit.**

In this document:

* **"Aefos"** and **"the Program"** mean the Aefos AI software — the RAD Studio
  Delphi plugin suite, its Lazarus/FPC edition, and the Aefos AI Components
  Suite — as distributed by the copyright holder under the GPL.
* **"You"** means a licensee of the Program.
* **"Convey"** has the meaning the GPL gives it in its section 0.

---

## 1. Output Exception — the code Aefos writes for you is yours

**Grant.** Code, text, configuration, project files and other material that
Aefos generates, suggests, completes, scaffolds, refactors or inserts into your
own project (together, the **"Output"**) is **not** covered by the GNU General
Public License, and is **not** a derivative work of Aefos for the purposes of
this licence.

To the extent that any part of Aefos's own source code — templates, snippets,
boilerplate, scaffolding, generated headers or the like — is reproduced in the
Output, the copyright holder grants you an unlimited, irrevocable, worldwide,
royalty-free permission to use, copy, modify and distribute that part **under
any licence you choose**, including a proprietary one.

**What this means in practice.** Using Aefos to develop software places **no
licensing obligation whatsoever on that software**. You may build closed-source,
commercial, proprietary products with Aefos and distribute them under whatever
terms you like. You do not have to publish your source. You do not have to
mention Aefos. Aefos is a tool, and running a tool over your code does not
infect your code.

**Scope.** This exception is about the *Output*. It does not grant permission to
redistribute Aefos itself, or a modified Aefos, outside the GPL — that is
governed by sections 2 and 3 below and by the GPL.

*(This clause follows the spirit of the GCC Runtime Library Exception: a
compiler that is free software must never make the programs it compiles
unfree.)*

---

## 2. Embarcadero and Platform Library Linking Exception

### 2.1 The problem this solves

Aefos is an **IDE plugin**. A RAD Studio design-time package (`.bpl`) cannot
exist at all without linking against Embarcadero's `designide` and the RAD
Studio runtime — those libraries are proprietary and are not GPL-compatible.
Without an explicit permission, the GPL's terms on combining with non-free
libraries would make it impossible to distribute a working Aefos build.

### 2.2 Grant

You have permission to **link or combine** Aefos, or any modified version of
Aefos, with:

* **Embarcadero RAD Studio runtime and design-time libraries** and their
  Delphi/C++Builder interface units — including but not limited to `rtl`,
  `vcl`, `vclx`, `vclie`, `vclimg`, `fmx`, `dbrtl`, `designide`, `ToolsAPI`,
  `FireDAC`, `IndyCore`/`IndyProtocols`, `soaprtl`, `xmlrtl`, the `dcl*`
  design-time packages, and any other library distributed by Embarcadero
  Technologies, Inc. as part of RAD Studio, Delphi or C++Builder;
* **Microsoft Edge WebView2** and the Microsoft Windows platform libraries and
  runtimes that Aefos calls or hosts;

and to **convey the resulting work**, including compiled design-time and
runtime packages (`.bpl`), executables and installers, under the terms of the
GNU General Public License version 3 — notwithstanding anything in that licence
to the contrary about combining GPL-covered work with libraries that are not
themselves under a GPL-compatible licence.

### 2.3 What this exception does *not* do

* It grants **no rights in Embarcadero's or Microsoft's software**. Those
  libraries remain licensed to you by their own vendors, under their own terms,
  and you must have a valid licence for them. This exception is a permission
  from the Aefos copyright holder only.
* It does **not** cover linking Aefos with arbitrary unrelated proprietary
  libraries. It is limited to the platform and IDE libraries listed above — the
  ones an IDE plugin cannot function without.
* The GPL still applies in full to Aefos's own source code. If you distribute a
  modified Aefos, you must still release your modifications under the GPL and
  provide the corresponding source.

---

## 3. Components Runtime Incorporation Exception

### 3.1 The problem this solves

The **Aefos AI Components Suite** (`components/`) is not a plugin — it is a
*library*. Its whole purpose is to be dropped into software somebody else wrote:
a developer adds the components to their own Delphi or Lazarus application, and
from then on that application serves its own MCP and talks to AI providers.
Almost every application that wants this is a commercial, proprietary
line-of-business system — an ERP, a point of sale, a warehouse or accounting
package.

Under the plain GPL, incorporating these units into such an application would
place the entire application under the GPL. That would make the Suite useless
for the one job it was written to do. So this exception opens that door — and
section 3.4 keeps shut the only door that has to stay shut.

### 3.2 The Components Runtime

The **"Components Runtime"** means the following files, and modified versions of
them:

* everything under `components/source/` and `components/package/`;
* `source/compat/Aefos.Compat.Json.pas` and
  `source/compat/Aefos.Compat.JsonFormat.pas` — the runtime package compiles
  these in and cannot be built without them.

It does **not** mean the rest of Aefos: the IDE plugin, its design-time
packages, the chat, the terminal, the installer, the licence client, or anything
else in this repository. Those remain under the GPL, with sections 1 and 2 only.

### 3.3 Grant

Subject to the condition in section 3.4, you have permission to:

* **incorporate** the Components Runtime into your own application, in source or
  compiled form — by linking it statically or dynamically, compiling it into
  your binary, or shipping its source inside your product's own source tree;
* **modify** the Components Runtime for the needs of that application, with **no
  obligation to publish those modifications, to contribute them back, or to
  offer their corresponding source** to anyone;
* **convey** the resulting application — including conveying its source code
  with the Components Runtime's source inside it — **under terms of your
  choosing, including proprietary and commercial terms**.

Incorporating the Components Runtime this way places **no licensing obligation
on your application**. You do not have to publish your source. You do not have
to adopt the GPL. Your product stays yours, and so do your changes.

### 3.4 The condition — not against Aefos itself

The permission in section 3.3 applies **only** where the application you convey
is not an **Aefos-Class Product**.

An **"Aefos-Class Product"** is software distributed, sold, hosted or otherwise
made available to others whose function — in whole, or in any distinguishable
part of it — is to provide software developers with any of:

* an AI assistant, chat, agent harness or code-generation facility for writing
  software;
* a terminal, console or command runner for a software development environment;
* an MCP (Model Context Protocol) server, client, bridge or gateway offered as a
  development tool, or as tooling for an IDE or a code editor;
* a plugin, extension, package or add-in for an IDE or a code editor that
  provides any of the above.

What it is called makes no difference, and neither does the price.

**If what you are building is an Aefos-Class Product, you do not lose the right
to build it.** You simply build it under the plain GNU General Public License
version 3, exactly like any other work derived from Aefos: you release the
complete corresponding source of your product under the GPL, and you carry the
attribution that section 4 requires. Competing with Aefos is permitted.
Competing with Aefos *behind closed source*, using Aefos's own code, is what
this condition declines to fund.

A line-of-business application that merely embeds an MCP server so an agent can
operate it — an ERP, a point of sale, a warehouse system, a clinic's records,
an accounting package — is **not** an Aefos-Class Product. That application is
precisely the case this exception exists for.

### 3.5 What this exception does *not* do

* It grants no right to use the names "Aefos AI" or "Aefos", or the Aefos logo.
  See [`TRADEMARK.md`](TRADEMARK.md).
* It covers nothing outside the Components Runtime as section 3.2 defines it.
* It does not relieve you of section 4.
* It grants no rights in anybody else's software. Third-party libraries you
  combine with the Components Runtime stay governed by their own licences.

---

## 4. Attribution

This section is a **requirement**, not a permission. **GPLv3 section 7(b)**
expressly allows a licence to require "preservation of specified reasonable
legal notices or author attributions", and that is all this is. Unlike the
permissions in this file, it is **not removable** under section 5.

**Always.** Keep the copyright notices and licence headers that are in the Aefos
files you convey, in whatever form you convey them.

**If you convey an application that incorporates the Components Runtime under
section 3** — a proprietary one included — name Aefos AI wherever your product
already lists the third-party software it uses: an about box, a credits or
licences screen, a `NOTICE` or `THIRD-PARTY` file, or the documentation. Your
choice which. In substance:

> Includes the Aefos AI Components Suite — Copyright © 2026 Isaque de Souza
> Pinheiro — https://github.com/ModernDelphiWorks/Aefos

Nothing beyond that is asked of you: no splash screen, no badge in your user
interface, no mention in your marketing.

**If you convey an Aefos-Class Product** (section 3.4), or any other work
derived from Aefos under the GPL, the credit must be **visible to the people who
use it** — in the about box, the start-up banner, the README or the
documentation — and it must say plainly that the product derives from Aefos AI
and where the original source can be found. Giving your product its own name is
your right; concealing where it came from is not.

---

## 5. These permissions are removable

As **GPLv3 section 7** expressly allows, you may **remove any or all of the
additional permissions in this file** — that is, sections 1, 2 and 3 — from any
copy of Aefos, or from any part of it, that you convey — and you may require that they be removed from
downstream copies you receive with material you add.

**Section 4 is not one of them.** Attribution is a requirement under GPLv3
section 7(b), not a permission, so there is nothing there to remove.

Removing an additional permission has **no effect on the rest of the licence**:
the GNU General Public License version 3 continues to apply in full to the
Program either way. Removing a permission simply means the recipient of that
copy gets the plain GPL without that extra freedom.

If you remove a permission, the sensible thing is to say so plainly in your
distribution, so your users are not misled by a copy of this file that no longer
describes what they received.

---

## 6. No warranty

These additional permissions change nothing about warranty or liability.
Sections 15, 16 and 17 of the GNU General Public License version 3 apply to
Aefos in full: **the Program is provided without any warranty**, and Aefos is a
harness for autonomous AI tools that can change, move and delete code and run
commands — **you are responsible for reviewing every change it makes, keeping
backups, and validating any generated output before you rely on it.**

---

## 7. Notes

* **Third-party components** bundled with or vendored into Aefos keep their own
  licences. See [`THIRD-PARTY-NOTICES.md`](THIRD-PARTY-NOTICES.md).
* This document is not legal advice and its authors are not lawyers. If you need
  certainty for a commercial deployment, have your own counsel read it.

---

Copyright © 2026 Isaque de Souza Pinheiro.
