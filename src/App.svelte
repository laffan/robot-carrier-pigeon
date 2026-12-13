<script lang="ts">
  import { onMount, untrack } from "svelte";
  import { app, threadKey } from "./lib/app.svelte";
  import { composer } from "./lib/compose.svelte";
  // The composer (with CodeMirror) loads on first use to keep startup light.
  const loadCompose = () => import("./components/Compose.svelte");
  import Onboarding from "./components/Onboarding.svelte";
  import Settings from "./components/Settings.svelte";
  import Sidebar from "./components/Sidebar.svelte";
  import ThreadList from "./components/ThreadList.svelte";
  import ThreadView from "./components/ThreadView.svelte";
  import Toasts from "./components/Toasts.svelte";
  import Console from "./components/Console.svelte";
  import { settings } from "./lib/settings.svelte";
  import { captureGlobalErrors } from "./lib/log.svelte";
  import { layout } from "./lib/layout.svelte";

  let settingsOpen = $state(false);

  const twoPane = $derived(layout.twoPane);
  const persistentSidebar = $derived(layout.persistentSidebar);

  // ---- swipe from the left edge to go back (one pane at a time) -----------

  /** How far the open conversation has been pulled to the right. */
  let pullX = $state(0);
  let pulling = $state(false);
  let releasing = $state(false);
  let edge: { x0: number; x: number; t: number; v: number } | null = null;

  function edgeDown(e: PointerEvent) {
    if (e.button !== 0 || releasing) return;
    (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId);
    edge = { x0: e.clientX, x: e.clientX, t: e.timeStamp, v: 0 };
    pulling = true;
  }

  function edgeMove(e: PointerEvent) {
    if (!edge) return;
    const dt = e.timeStamp - edge.t;
    if (dt > 0) edge.v = (e.clientX - edge.x) / dt;
    edge.x = e.clientX;
    edge.t = e.timeStamp;
    pullX = Math.max(0, e.clientX - edge.x0);
  }

  function edgeUp() {
    if (!edge) return;
    const w = window.innerWidth;
    const back = pullX > w * 0.33 || (edge.v > 0.45 && pullX > 24);
    edge = null;
    pulling = false;
    releasing = true;
    pullX = back ? w : 0;
    setTimeout(() => {
      if (back) app.closeThread();
      releasing = false;
      pullX = 0;
    }, 200);
  }

  // An inline reply lives under its conversation: leaving the conversation
  // keeps it as a draft, as in Gmail.
  $effect(() => {
    const d = composer.draft;
    if (!d || !composer.inline) return;
    const here = !!app.open && app.open.account === d.account && app.open.id === d.threadId;
    if (!here) untrack(() => composer.close());
  });

  onMount(() => {
    captureGlobalErrors();
    app.init();
    // Size classes, and sheets kept above the on-screen keyboard.
    const stopLayout = layout.start();

    // Keep the mailbox fresh while the app is in front.
    const timer = setInterval(() => {
      if (document.visibilityState === "visible") app.refresh("every 60 s");
    }, 60_000);
    const onVisible = () => document.visibilityState === "visible" && app.refresh("app in front");
    document.addEventListener("visibilitychange", onVisible);
    window.addEventListener("keydown", onKey);
    return () => {
      stopLayout();
      document.removeEventListener("visibilitychange", onVisible);
      window.removeEventListener("keydown", onKey);
      clearInterval(timer);
    };
  });

  let pendingG = false;

  /** Gmail keyboard shortcuts (for iPad keyboards and macOS). */
  function onKey(e: KeyboardEvent) {
    const t = e.target as HTMLElement | null;
    if (t && (t.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName))) return;
    if (e.metaKey || e.ctrlKey || e.altKey) return;
    // Shortcuts stay on beside an inline reply (the editor itself is excluded above).
    if ((composer.draft && !composer.inline) || settingsOpen) return;
    const key = e.key;
    const open = app.open ? [threadKey(app.open)] : [];
    const targets = app.selection.size ? [...app.selection] : open;

    if (pendingG) {
      pendingG = false;
      const map: Record<string, string> = { i: "INBOX", p: "PINNED", t: "SENT", d: "DRAFT", a: "ALL" };
      if (map[key]) {
        e.preventDefault();
        app.setView({ kind: "label", label: map[key] });
      }
      return;
    }

    const idx = app.open ? app.threads.findIndex((x) => threadKey(x) === threadKey(app.open!)) : -1;
    switch (key) {
      case "g":
        pendingG = true;
        setTimeout(() => (pendingG = false), 1200);
        return;
      case "c":
        e.preventDefault();
        composer.openNew();
        return;
      case "/":
        e.preventDefault();
        window.dispatchEvent(new CustomEvent("carrier:search"));
        return;
      case "j":
      case "ArrowDown": {
        if (key === "ArrowDown" && !app.open) return;
        const next = app.threads[idx + 1];
        if (next) app.openThread(next);
        e.preventDefault();
        return;
      }
      case "k":
      case "ArrowUp": {
        if (key === "ArrowUp" && !app.open) return;
        const prev = app.threads[Math.max(0, idx - 1)];
        if (prev && idx > 0) app.openThread(prev);
        e.preventDefault();
        return;
      }
      case "e":
      case "y":
        if (targets.length) app.archive(targets);
        return;
      case "#":
      case "Delete":
        if (targets.length) app.trash(targets);
        return;
      case "p":
        if (targets.length) app.togglePin(targets);
        return;
      case "U":
        if (app.selection.size) app.setRead(targets, false);
        else if (app.open) app.markOpenUnread();
        return;
      case "I":
        if (targets.length) app.setRead(targets, true);
        return;
      case "!":
        if (targets.length) app.reportSpam(targets);
        return;
      case "x":
        if (app.open) {
          const k = threadKey(app.open);
          if (app.selection.has(k)) app.selection.delete(k);
          else app.selection.add(k);
        }
        return;
      case "u":
      case "Escape":
        if (app.selection.size) app.selection.clear();
        else if (app.open) app.closeThread();
        return;
      case "Enter":
      case "o":
        if (!app.open && app.threads[0]) app.openThread(app.threads[0]);
        return;
      case "r":
      case "a":
      case "f": {
        const th = app.thread;
        const last = th?.messages.filter((m) => !m.labelIds.includes("DRAFT")).at(-1);
        if (!th || !last) return;
        e.preventDefault();
        if (key === "f") composer.openForward(th, last);
        else composer.openReply(th, last, key === "a" ? "replyAll" : "reply");
        return;
      }
    }
  }
</script>

{#if !app.ready}
  <div class="boot"><span class="spinner"></span></div>
{:else if !app.accounts.length}
  <Onboarding />
{:else}
  <div class="shell" class:two={twoPane}>
    {#if persistentSidebar}
      <aside class="side"><Sidebar onsettings={() => (settingsOpen = true)} /></aside>
    {/if}
    <!-- One pane at a time: the list stays underneath the open conversation,
         so a swipe back shows it where it was. -->
    <div class="listpane" inert={!twoPane && !!app.open} aria-hidden={!twoPane && !!app.open ? "true" : undefined}>
      <ThreadList {persistentSidebar} />
    </div>
    {#if twoPane}
      <div class="readpane">
        {#if app.open}
          <ThreadView showBack={false} />
        {:else}
          <div class="blank"></div>
        {/if}
      </div>
    {:else if app.open}
      <div
        class="fullreader"
        class:pulled={pullX > 0}
        class:releasing
        style:transform={pullX > 0 ? `translate3d(${pullX}px, 0, 0)` : undefined}
      >
        <ThreadView showBack={true} />
        <!-- svelte-ignore a11y_no_static_element_interactions -->
        <div
          class="edge"
          class:pulling
          onpointerdown={edgeDown}
          onpointermove={edgeMove}
          onpointerup={edgeUp}
          onpointercancel={edgeUp}
        ></div>
      </div>
    {/if}
  </div>

  {#if !persistentSidebar && app.sidebarOpen}
    <!-- svelte-ignore a11y_click_events_have_key_events -->
    <!-- svelte-ignore a11y_no_static_element_interactions -->
    <div class="drawer-scrim" onclick={() => (app.sidebarOpen = false)}></div>
    <aside class="drawer"><Sidebar onsettings={() => ((app.sidebarOpen = false), (settingsOpen = true))} /></aside>
  {/if}
{/if}

{#if composer.draft && !composer.inline}
  {#await loadCompose() then { default: Compose }}
    <Compose />
  {/await}
{/if}

{#if settingsOpen}
  <Settings onclose={() => (settingsOpen = false)} />
{/if}

{#if app.ready && settings.value.consoleOpen}
  <Console />
{/if}

<Toasts />

<style>
  .boot {
    height: 100%;
    display: flex;
    align-items: center;
    justify-content: center;
  }
  /* The activity console (components/Console.svelte) sets --console-h while open. */
  .shell {
    display: flex;
    height: calc(100% - var(--console-h, 0px));
    padding-left: var(--safe-left);
    padding-right: var(--safe-right);
  }
  .side {
    width: 248px;
    flex: none;
    border-right: 1px solid var(--line);
  }
  .listpane {
    flex: 1;
    min-width: 0;
  }
  .two .listpane {
    flex: none;
    width: clamp(340px, 34vw, 440px);
  }
  .readpane {
    flex: 1;
    min-width: 0;
  }
  .blank {
    height: 100%;
    background: var(--bg);
  }
  /* Above the on-screen keyboard: --vvtop and --kb come from lib/layout. */
  .fullreader {
    position: fixed;
    top: var(--vvtop, 0px);
    left: 0;
    right: 0;
    bottom: max(var(--console-h, 0px), var(--kb, 0px));
    z-index: 20;
    background: var(--bg);
    padding-left: var(--safe-left);
    padding-right: var(--safe-right);
    animation: slide 0.22s cubic-bezier(0.2, 0.9, 0.3, 1);
  }
  .fullreader.pulled {
    box-shadow: -8px 0 24px rgba(0, 0, 0, 0.12);
  }
  .fullreader.releasing {
    transition: transform 0.2s ease-out;
  }
  /* The strip along the left edge that takes the swipe back. It starts
     below the header so it doesn't overlap the Back button. */
  .edge {
    position: absolute;
    left: 0;
    top: calc(var(--header-h) + var(--safe-top));
    /* Clear of the phone's bottom bar. */
    bottom: calc(52px + var(--safe-bottom));
    width: calc(16px + var(--safe-left));
    z-index: 5;
    touch-action: none;
  }
  @keyframes slide {
    from {
      transform: translateX(30px);
      opacity: 0.6;
    }
  }
  .drawer-scrim {
    position: fixed;
    inset: 0 0 var(--console-h, 0px) 0;
    background: rgba(0, 0, 0, 0.22);
    z-index: 40;
    animation: fade 0.18s;
  }
  .drawer {
    position: fixed;
    top: 0;
    bottom: var(--console-h, 0px);
    left: 0;
    width: min(300px, 84vw);
    z-index: 41;
    box-shadow: var(--shadow);
    animation: drawer 0.22s cubic-bezier(0.2, 0.9, 0.3, 1);
  }
  @keyframes drawer {
    from {
      transform: translateX(-100%);
    }
  }
  @keyframes fade {
    from {
      opacity: 0;
    }
  }
</style>
