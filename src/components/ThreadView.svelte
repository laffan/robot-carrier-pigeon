<script lang="ts">
  import { onDestroy, tick } from "svelte";
  import { ArrowLeft, Archive, Trash2, Mail, Ellipsis, Reply, ReplyAll, Forward, Inbox, FolderInput, Tag, Pin } from "@lucide/svelte";
  import { app, threadKey } from "../lib/app.svelte";
  import { composer } from "../lib/compose.svelte";
  import { contacts } from "../lib/contacts.svelte";
  import { settings } from "../lib/settings.svelte";
  import { layout } from "../lib/layout.svelte";
  import MessageItem from "./MessageItem.svelte";
  import Popover from "./Popover.svelte";
  import LabelPicker from "./LabelPicker.svelte";
  // Shares the lazily loaded composer chunk with App.
  const loadCompose = () => import("./Compose.svelte");

  interface Props {
    showBack: boolean;
  }
  let { showBack }: Props = $props();

  let expanded = $state<Set<string>>(new Set());
  let moreOpen = $state(false);
  let moreAnchor = $state<HTMLElement>();
  let picker = $state<"move" | "labels" | null>(null);
  let scroller = $state<HTMLDivElement>();

  const thread = $derived(app.thread);
  const key = $derived(app.open ? threadKey(app.open) : "");
  const keys = $derived(key ? [key] : []);
  const labels = $derived(thread?.labelIds ?? []);
  const inInbox = $derived(labels.includes("INBOX"));
  const inTrash = $derived(labels.includes("TRASH"));
  const inSpam = $derived(labels.includes("SPAM"));
  const pinned = $derived(labels.includes("PINNED"));
  /** A reply or forward to this conversation is being written beneath it. */
  const replying = $derived(!!thread && composer.isInlineFor(thread.account, thread.id));
  // Hide the Gmail copy of the draft being edited inline.
  const shown = $derived(thread?.messages.filter((m) => !(replying && composer.savedMessageIds.includes(m.id))) ?? []);
  const real = $derived(thread?.messages.filter((m) => !m.labelIds.includes("DRAFT")) ?? []);
  const lastReal = $derived(real[real.length - 1]);
  const userLabels = $derived.by(() => {
    if (!thread) return [];
    const user = app.userLabels(thread.account);
    return user.filter((l) => labels.includes(l.id)).map((l) => ({ id: l.id, name: l.name }));
  });

  // Expand unread messages and the latest one, like Gmail. Messages that
  // arrive while the conversation is open (e.g. your reply) open too.
  let lastThreadId = "";
  let known = new Set<string>();
  $effect(() => {
    if (!thread) return;
    if (thread.id !== lastThreadId) {
      lastThreadId = thread.id;
      known = new Set(thread.messages.map((m) => m.id));
      const open = new Set<string>();
      thread.messages.forEach((m) => {
        if (m.labelIds.includes("UNREAD")) open.add(m.id);
      });
      if (lastReal) open.add(lastReal.id);
      expanded = open;
      contacts.harvest(thread);
      settleOn(lastReal?.id);
      return;
    }
    const fresh = thread.messages.filter((m) => !known.has(m.id) && !m.labelIds.includes("DRAFT"));
    if (fresh.length) {
      fresh.forEach((m) => known.add(m.id));
      expanded = new Set([...expanded, ...fresh.map((m) => m.id)]);
    }
  });

  // ---- opening at the latest message --------------------------------------
  //
  // A conversation opens with the top of its latest message at the middle of
  // the reading pane (or scrolled as far as it goes). Message bodies load in
  // frames that grow after they render, which moves everything below them, so
  // the position is kept until the reader scrolls, taps or types, or a few
  // seconds pass.

  const SETTLE_MS = 4000;
  let settle: { id: string; until: number; observer: ResizeObserver } | null = null;

  async function settleOn(id: string | undefined) {
    stopSettling();
    await tick();
    const el = scroller;
    const inner = el?.querySelector(".inner");
    if (!id || !el || !inner) return el?.scrollTo({ top: 0 });
    const observer = new ResizeObserver(() => {
      if (settle && Date.now() < settle.until) place();
      else stopSettling();
    });
    settle = { id, until: Date.now() + SETTLE_MS, observer };
    observer.observe(inner);
    place();
    el.addEventListener("wheel", stopSettling, { passive: true, once: true });
    el.addEventListener("touchstart", stopSettling, { passive: true, once: true });
    el.addEventListener("pointerdown", stopSettling, { once: true });
    window.addEventListener("keydown", stopSettling, { once: true });
  }

  function place() {
    const el = scroller;
    const msg = settle && el?.querySelector<HTMLElement>(`[data-message-id="${CSS.escape(settle.id)}"]`);
    if (!el || !msg) return;
    const top = msg.getBoundingClientRect().top - el.getBoundingClientRect().top + el.scrollTop;
    el.scrollTop = Math.max(0, top - el.clientHeight / 2);
  }

  function stopSettling() {
    if (!settle) return;
    settle.observer.disconnect();
    settle = null;
    scroller?.removeEventListener("wheel", stopSettling);
    scroller?.removeEventListener("touchstart", stopSettling);
    scroller?.removeEventListener("pointerdown", stopSettling);
    window.removeEventListener("keydown", stopSettling);
  }

  onDestroy(stopSettling);

  function toggle(id: string) {
    const next = new Set(expanded);
    if (next.has(id)) next.delete(id);
    else next.add(id);
    expanded = next;
  }

  function reply(mode: "reply" | "replyAll" | "forward") {
    if (!thread || !lastReal) return;
    if (mode === "forward") composer.openForward(thread, lastReal);
    else composer.openReply(thread, lastReal, mode);
  }

  const multipleRecipients = $derived(lastReal ? lastReal.to.length + lastReal.cc.length > 1 : false);

  /** The bottom bar's reply button follows the default reply setting. */
  const phoneReplyAll = $derived(settings.value.defaultReply === "replyAll" && multipleRecipients);
</script>

{#snippet actions()}
  {#if thread}
    {#if inTrash}
      <button class="text-btn" onclick={() => app.restoreFromTrash(keys)}>Restore</button>
      <button class="text-btn danger" onclick={() => app.deleteForever(keys)}>Delete forever</button>
    {:else if inSpam}
      <button class="text-btn" onclick={() => app.notSpam(keys)}>Not spam</button>
      <button class="icon-btn" aria-label="Delete" title="Delete (#)" onclick={() => app.trash(keys)}><Trash2 size={19} strokeWidth={1.7} /></button>
    {:else}
      {#if inInbox}
        <button class="icon-btn" aria-label="Archive" title="Archive (e)" onclick={() => app.archive(keys)}><Archive size={19} strokeWidth={1.7} /></button>
      {:else}
        <button class="icon-btn" aria-label="Move to Inbox" title="Move to Inbox" onclick={() => app.moveToInbox(keys)}><Inbox size={19} strokeWidth={1.7} /></button>
      {/if}
      <button class="icon-btn" aria-label="Delete" title="Delete (#)" onclick={() => app.trash(keys)}><Trash2 size={19} strokeWidth={1.7} /></button>
      <button class="icon-btn" aria-label="Mark unread" title="Mark unread (shift+u)" onclick={() => app.markOpenUnread()}><Mail size={19} strokeWidth={1.7} /></button>
      <button class="icon-btn" class:on={pinned} aria-label={pinned ? "Unpin" : "Pin"} title={pinned ? "Unpin (p)" : "Pin to top (p)"} onclick={() => app.togglePin(keys)}>
        <Pin size={19} strokeWidth={1.7} fill={pinned ? "currentColor" : "none"} />
      </button>
      <button class="icon-btn" aria-label="More" bind:this={moreAnchor} onclick={() => (moreOpen = !moreOpen)}><Ellipsis size={19} strokeWidth={1.7} /></button>
    {/if}
  {/if}
{/snippet}

<section class="reader">
  <header>
    {#if showBack}
      <button class="icon-btn" aria-label="Back" onclick={() => app.closeThread()}><ArrowLeft size={20} strokeWidth={1.7} /></button>
    {/if}
    {#if !layout.compact}
      <div class="actions">{@render actions()}</div>
    {/if}
  </header>

  <div class="scroll body" bind:this={scroller}>
    {#if app.threadLoading && !thread}
      <div class="center"><span class="spinner"></span></div>
    {:else if app.threadError}
      <div class="center">
        <p class="muted">{app.threadError}</p>
        <button class="text-btn" onclick={() => app.open && app.openThread(app.open)}>Try again</button>
      </div>
    {:else if thread}
      <div class="inner">
        <h1>{thread.subject || "(no subject)"}</h1>
        {#if userLabels.length}
          <div class="labels">
            {#each userLabels as l (l.id)}<span class="label">{l.name}</span>{/each}
          </div>
        {/if}
        {#each shown as m (m.id)}
          <MessageItem thread={thread} message={m} expanded={expanded.has(m.id)} ontoggle={() => toggle(m.id)} />
        {/each}
        {#if replying}
          {#await loadCompose() then { default: Compose }}
            <Compose inline />
          {/await}
        {:else if lastReal}
          <div class="replybar">
            {#if settings.value.defaultReply === "replyAll" && multipleRecipients}
              <button class="pill" onclick={() => reply("replyAll")}><ReplyAll size={16} strokeWidth={1.7} /> Reply all</button>
              <button class="pill" onclick={() => reply("reply")}><Reply size={16} strokeWidth={1.7} /> Reply</button>
            {:else}
              <button class="pill" onclick={() => reply("reply")}><Reply size={16} strokeWidth={1.7} /> Reply</button>
              {#if multipleRecipients}<button class="pill" onclick={() => reply("replyAll")}><ReplyAll size={16} strokeWidth={1.7} /> Reply all</button>{/if}
            {/if}
            <button class="pill" onclick={() => reply("forward")}><Forward size={16} strokeWidth={1.7} /> Forward</button>
          </div>
        {/if}
      </div>
    {/if}
  </div>
  {#if layout.compact && thread}
    <!-- On a phone the actions sit at the bottom, within thumb reach. -->
    <footer class="bar">
      {@render actions()}
      {#if lastReal && !replying && !inTrash && !inSpam}
        <button class="icon-btn" aria-label={phoneReplyAll ? "Reply all" : "Reply"} onclick={() => reply(phoneReplyAll ? "replyAll" : "reply")}>
          {#if phoneReplyAll}<ReplyAll size={20} strokeWidth={1.7} />{:else}<Reply size={20} strokeWidth={1.7} />{/if}
        </button>
      {/if}
    </footer>
  {/if}
</section>

<Popover open={moreOpen} anchor={moreAnchor} onclose={() => (moreOpen = false)}>
  <button onclick={() => ((moreOpen = false), (picker = "move"))}><span class="mi"><FolderInput size={15} strokeWidth={1.7} /> Move to…</span></button>
  <button onclick={() => ((moreOpen = false), (picker = "labels"))}><span class="mi"><Tag size={15} strokeWidth={1.7} /> Labels…</span></button>
  <hr />
  <button onclick={() => ((moreOpen = false), app.reportSpam(keys))}>Report spam</button>
</Popover>

{#if picker}
  <LabelPicker {keys} mode={picker} onclose={() => (picker = null)} />
{/if}

<style>
  .reader {
    display: flex;
    flex-direction: column;
    height: 100%;
    min-width: 0;
    background: var(--bg);
  }
  header {
    display: flex;
    align-items: center;
    gap: 4px;
    height: calc(var(--header-h) + var(--safe-top));
    padding: var(--safe-top) 10px 0 10px;
    flex: none;
  }
  .actions {
    margin-left: auto;
    display: flex;
    align-items: center;
    gap: 2px;
  }
  .body {
    flex: 1;
    min-height: 0;
  }
  .inner {
    max-width: 820px;
    margin: 0 auto;
    padding: 8px 28px calc(40px + var(--safe-bottom));
  }
  @media (max-width: 640px) {
    .inner {
      padding: 4px 18px calc(32px + var(--safe-bottom));
    }
  }
  /* A phone: more of the width for the message, and the bar below. */
  :global(:root.compact) .inner {
    padding: 4px 14px 32px;
  }
  .bar {
    display: flex;
    align-items: center;
    justify-content: space-around;
    flex: none;
    min-height: 50px;
    padding: 2px 8px var(--safe-bottom);
    border-top: 1px solid var(--line);
    background: var(--bg);
  }
  :global(:root.compact) .pill {
    min-height: 44px;
  }
  .bar .text-btn {
    flex: none;
  }
  h1 {
    font-size: calc(22rem / 15);
    line-height: 1.3;
    font-weight: 600;
    letter-spacing: -0.015em;
    margin: 6px 0 8px;
    word-break: break-word;
  }
  .labels {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
    margin-bottom: 8px;
  }
  .label {
    font-size: calc(12rem / 15);
    color: var(--text-2);
    background: var(--bg-3);
    padding: 2px 8px;
    border-radius: 6px;
  }
  .replybar {
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
    padding: 20px 0 0;
  }
  .pill {
    display: inline-flex;
    align-items: center;
    gap: 8px;
    padding: 9px 16px;
    border: 1px solid var(--line-2);
    border-radius: 999px;
    font-size: calc(14rem / 15);
    color: var(--text);
  }
  .pill:hover {
    background: var(--bg-hover);
  }
  .center {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 8px;
    padding: 80px 20px;
  }
  .mi {
    display: inline-flex;
    align-items: center;
    gap: 10px;
  }
</style>
