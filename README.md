# Advanced Speaker

Justin's personal training ground for becoming a better conversationalist: small talk, everyday conversations, and speaking in general.

## The vision (so far)

> A practice space where I talk with realistic people, from easy to hard, and learn to carry the conversation. When I get stuck, Marcus shows me what he'd say. Afterwards I get honest feedback, so every conversation makes me better than the last.

- **Marcus** is the person I'm working toward (and then past). He's a high-level conversationalist: great questions, shares openly, makes talking easy.
- **Practice partners** are realistic people, because real life isn't Marcus. Real people give one-word answers and ask "so what do you do?"
- **The goal** is to be Marcus *for other people*, carrying the conversation when they don't help.

This vision is still growing. See [`ideas.md`](ideas.md).

## The app

**Live page:** https://claude.ai/artifact/MRdM65XaMdgJsVa4bUR7ee (source: [`app/advanced-speaker.html`](app/advanced-speaker.html))

- **Practice:** pick a place and a level, then talk (type or use the mic). Hit **Marcus?** when stuck, and **Pause & get feedback** when done. Save it to the journal.
- **Playbook:** every best practice. Earned ones light up green and link to the session where you earned them. Add your own anytime.
- **Journal:** every saved session with the full conversation, wins, and things to try.

**How the page and these files stay in sync:** the page saves sessions and practices to its own database. When Justin asks Claude to sync, Claude reads that database and updates `sessions/` and `best-practices.md` here, so these MD files remain the long-term memory to build on.

## What's in here

| File | What it is |
|---|---|
| [`best-practices.md`](best-practices.md) | The living list of what works. Justin and Claude both add to it. |
| [`sessions/`](sessions/) | Every practice conversation, with what I did well and what to try next. |
| [`ideas.md`](ideas.md) | Parking lot for where this vision could go next. |
| [`notes/original-notes.md`](notes/original-notes.md) | My original raw notes (from a book and YouTube), kept as-is. |

## Practice levels

| Level | Partner | What it's like |
|---|---|---|
| 1 | The Easy One | Friendly and chatty, like Marcus. Warm-up. |
| 2 | The Average Person | Polite, but rarely asks anything back. |
| 3 | The Closed Book | One-word answers. You have to dig. |
| 4 | The Awkward Moment | Distracted, going badly, long silences. |

## How to practise

Ask Claude for a practice conversation ("surprise me" works). Reply like real life.
- Say **"Marcus?"** when stuck to see what he'd say.
- Say **"pause"** any time for feedback.
- After each session, Claude saves it to `sessions/` and adds anything new to `best-practices.md`.
