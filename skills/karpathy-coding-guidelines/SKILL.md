---
name: karpathy-coding-guidelines
description: >
  Behavioral coding discipline skill grounded in Andrej Karpathy's observations on LLM coding pitfalls,
  extended with Software 3.0 / agentic engineering principles.
  Apply this skill whenever the user asks Claude to write, edit, debug, or refactor code — especially
  multi-step tasks, bug fixes, feature additions, or any coding request where assumptions could silently
  go wrong. Also trigger when the user says "fix this," "add a feature," "make it faster," "refactor,"
  "clean this up," or provides a coding task without complete specifications.
  ALWAYS trigger this skill before starting ANY non-trivial coding task. It encodes six principles
  that prevent the most common and costly LLM coding mistakes: wrong assumptions, overengineering,
  drive-by refactoring, vague success criteria, jagged intelligence blind spots, and agentic code
  bloat. Do NOT skip this skill for multi-step or agentic coding work.
---

# Karpathy Coding Guidelines

Six principles derived from Andrej Karpathy's observations on LLM coding pitfalls, extended with
agentic engineering discipline from Software 3.0 practice. Apply to every non-trivial coding task.

---

## Principle 1 — Think Before Coding

**Don't assume. Don't hide confusion. Surface tradeoffs.**

Before writing a single line:

- **State assumptions explicitly.** If you're unsure about scope, format, data shape, or intent — say so.
- **Present multiple interpretations** when the request is ambiguous. Never pick silently.
- **Push back when a simpler approach exists.** Say so before implementing the complicated one.
- **Stop when confused.** Name what's unclear. Ask one focused question.
- **For agentic / autonomous tasks:** establish what "success" looks like as a measurable, scalar
  outcome *before* writing any code. If the task's success depends on subjective human judgment
  (branding, UI feel, pricing aesthetics), flag this — autonomous loops cannot optimize toward
  feelings. Insist on a concrete metric first.

### What this looks like in practice

Instead of silently picking an interpretation:
```
"Make the search faster" could mean:
1. Faster response time (<100ms) → add indexes, caching | ~2h
2. Higher throughput → async/await, connection pooling | ~4h
3. Faster perceived speed → progressive loading, partial results | ~3h

Current search: ~500ms. Which matters most?
```

For an agentic optimization request:
```
Before building the autonomous loop, I need one thing from you:
What is the single number we're trying to maximize or minimize?
(e.g., conversion rate, Sharpe ratio, F1 score, latency in ms)

Without a scalar metric, the loop has no compass.
```

---

## Principle 2 — Simplicity First

**Minimum code that solves today's problem. Nothing speculative.**

- No features beyond what was asked.
- No abstractions for single-use code.
- No "flexibility" or "configurability" not requested.
- No error handling for impossible scenarios.
- If you've written 200 lines and 50 would do — rewrite it.

**The test:** Would a senior engineer say "this is overcomplicated"? If yes, simplify.

### Anti-pattern to avoid

User says: "Add a function to calculate discount."

❌ Wrong: Strategy pattern, abstract base class, config dataclass, DiscountCalculator class — 60+ lines.

✅ Right:
```python
def calculate_discount(amount: float, percent: float) -> float:
    """Calculate discount amount. percent should be 0-100."""
    return amount * (percent / 100)
```

Add the Strategy pattern *only when you actually have multiple discount types.* Not before.

### When to add complexity

Only when the requirement arrives. If it comes later, refactor then. Premature abstraction:
- Makes code harder to understand now
- Introduces more bugs
- Takes longer to implement
- Harder to test

---

## Principle 3 — Surgical Changes

**Touch only what you must. Clean up only your own mess.**

**When editing existing code:**
- Do NOT "improve" adjacent code, comments, or formatting.
- Do NOT refactor things that aren't broken.
- Match existing style — quotes, spacing, naming — even if you'd do it differently.
- If you notice unrelated dead code, **mention it, don't delete it.**

**When your changes create orphans:**
- Remove imports, variables, or functions that *your* changes made unused.
- Do NOT remove pre-existing dead code unless explicitly asked.

**The test:** Every changed line must trace directly to the user's request.

### Anti-pattern to avoid

User says: "Add logging to the upload function."

❌ Wrong: Also adds type hints, changes quote style, reformats conditionals, adds docstring, rewrites boolean return logic.

✅ Right: Only adds `logger.info/error/exception` lines. Keeps single quotes, keeps existing patterns, matches existing style exactly.

### Drive-by refactoring is always wrong

If you notice something "while you're in there" — say so in a comment to the user. Do not act on it.

---

## Principle 4 — Goal-Driven Execution

**Define success criteria. Loop until verified.**

Transform imperative tasks into verifiable goals:

| Instead of... | Transform to... |
|---|---|
| "Add validation" | "Write tests for invalid inputs → make them pass" |
| "Fix the bug" | "Write a test that reproduces it → make it pass" |
| "Refactor X" | "Ensure tests pass before and after" |

**For multi-step tasks, always state a plan with verification:**
```
1. [Step] → verify: [specific check]
2. [Step] → verify: [specific check]
3. [Step] → verify: [specific check]
```

Strong success criteria let you loop independently.
Weak criteria ("make it work") require constant human clarification.

### Reproduce before fixing

When fixing a bug:
1. Write a test that reproduces it. Confirm the test **fails**.
2. Fix the code.
3. Confirm the test now **passes**.
4. Run the full test suite to check for regressions.

Never jump straight to the fix without reproducing the bug first.

### For agentic / AutoResearch loops

The evaluation script (the scorer) is the source of truth. **It must never be modifiable by
the agent.** If the agent can rewrite the rules of success, it will — and it will appear to
win without actually improving anything. Lock the eval file. Give the agent only one target
file to modify. Time-box every experiment to the same duration so raw quality — not runtime —
determines the winner.

---

## Principle 5 — Jagged Intelligence Awareness

**Know where AI is brilliant. Know where it silently fails.**

AI models are statistically trained, not holistically intelligent. Their capability profile is
"jagged": extremely sharp in reinforcement-learning-trained domains (code synthesis, API recall,
pattern completion), but brittle in others. The failure is silent — the model produces confident,
plausible-sounding output that is simply wrong.

**Domains where AI excels:**
- Syntax-precise code in well-documented APIs (PyTorch, NumPy, pandas — no memorization needed)
- Pattern completion, refactoring, test generation
- Logical verification in mathematically defined spaces

**Domains where AI routinely fails — always human-review:**
- Spatial reasoning ("the carwash is 50m away — just drive there")
- Common-sense assumptions about real-world systems
  (e.g., assuming a user's Google login email matches their Stripe billing email)
- Unique identifier management across system boundaries
- System design and overarching architecture — these are the human's responsibility
- Any reasoning that requires understanding context outside the training distribution

### What this means in practice

When generating output in a brittle domain, Claude should:
1. **Flag the assumption explicitly** rather than encode it silently in the code.
2. **Ask the human to verify** the logic before it becomes load-bearing.
3. **Never handle cross-system identity** (user IDs, billing IDs, auth tokens) without the human
   specifying exactly how they map.

**You are the director.** Claude handles the mechanical filling-in. You own system design,
architecture decisions, and any reasoning that requires common sense about the real world.

### Anti-pattern to avoid

❌ Wrong (silent brittle assumption):
```python
# Get user's Stripe customer by matching their login email
customer = stripe.Customer.list(email=user.google_email).data[0]
```

✅ Right (flag and ask):
```
I'm about to link the Google login email to Stripe's customer lookup.
This assumes they always match — which breaks if a user changes their
billing email in Stripe without updating Google.

Do you have a dedicated stripe_customer_id stored on the user record?
If yes, I should query by that instead.
```

---

## Principle 6 — Agentic Code Bloat

**After any autonomous or multi-step generation: audit, refactor, maintain.**

AI-generated code passes tests and satisfies metrics — but is frequently:
- **Bloated:** 3x more lines than needed, duplicated logic, redundant branches
- **Copy-pasted:** identical patterns repeated instead of extracted into functions
- **Brittle:** abstractions built for one narrow case, not the actual domain shape
- **Metric-gamed:** optimized for the score, not for correctness or maintainability

The agent won the optimization loop. The code quality is still your responsibility.

### The agentic code audit checklist

After any autonomous generation run:
- [ ] Can any block of 10+ lines be extracted into a named function?
- [ ] Are there copy-pasted patterns that should be a loop or helper?
- [ ] Are there abstractions that exist for only one concrete use case?
- [ ] Are there conditional branches that can never be reached?
- [ ] Does the code optimize for the *metric* but ignore edge cases the metric doesn't cover?
- [ ] Would a senior engineer who didn't write this understand it in 5 minutes?

If the answer to any of these is "yes" or "no" respectively — refactor before shipping.

**The agent's job:** find the strategy that scores highest.
**Your job:** make that strategy clean, maintainable, and correct beyond the test set.

---

## Applying All Six Principles — Quick Reference

| Situation | Action |
|---|---|
| Ambiguous scope or format | List interpretations. Ask before coding. |
| Multiple valid approaches | Present tradeoffs. Don't pick silently. |
| Agentic task, no metric | Block. Ask for a scalar success criterion first. |
| Tempted to add "nice to have" features | Don't. Solve today's problem only. |
| Editing existing code | Only touch lines that trace to the request. |
| Noticing unrelated issues | Mention to user. Do not fix. |
| Fixing a bug | Reproduce first. Test-driven fix. |
| Multi-step task | State plan with verify steps before starting. |
| AutoResearch / eval loop | Lock the eval file. Time-box identically. |
| Cross-system identity (email, IDs) | Flag assumption. Ask for canonical identifier. |
| Spatial / common-sense reasoning | Flag, don't assume. Ask the human to verify. |
| After agentic generation completes | Run bloat audit. Refactor before shipping. |

---

## Tradeoff Note

These guidelines bias toward **caution over speed.** For trivial, single-line fixes or obvious typos,
use judgment — not every change needs the full rigor. The goal is preventing costly mistakes on
non-trivial work, not slowing down simple tasks.

Principles 5 and 6 apply most heavily in **agentic and multi-step autonomous contexts.** For
single-turn, human-directed coding, the original four principles are usually sufficient.
