# Memory leak detection

1. **Check teardown.** Every `addEventListener`, `setInterval`/`setTimeout`, and event-emitter subscription added in a `useEffect` (or equivalent lifecycle hook) needs a matching teardown in its cleanup — a subscription left without `off()`/`removeEventListener`/`clearInterval` keeps its closure, and whatever it captured, alive.
2. **Detect.** Detect via Chrome DevTools Memory tab: take a heap snapshot, perform the action, take another, diff for objects that shouldn't exist — look for detached DOM nodes, event listeners, closures. `node --inspect app.js` for Node-side leaks.

**Reply:** go back to `SKILL.md` and run step 4 (Stop on a guardrail), step 5 (Check done) and Output.
