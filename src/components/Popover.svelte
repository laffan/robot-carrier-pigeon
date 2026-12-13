<script lang="ts">
  import type { Snippet } from "svelte";
  import { layout, placeMenu } from "../lib/layout.svelte";

  interface Props {
    open: boolean;
    anchor?: HTMLElement;
    onclose: () => void;
    align?: "left" | "right";
    children: Snippet;
  }
  let { open, anchor, onclose, align = "right", children }: Props = $props();

  let pop = $state<HTMLDivElement>();
  let pos = $state({ top: 0, left: 0 });

  // Below the button, or above it when there's no room below (a button in a
  // phone's bottom bar), and always inside the window and above the keyboard.
  $effect(() => {
    if (!open || !anchor || !pop) return;
    const r = anchor.getBoundingClientRect();
    pos = placeMenu(
      r,
      { width: pop.offsetWidth, height: pop.offsetHeight },
      { width: window.innerWidth, height: window.innerHeight - layout.keyboard },
      align,
    );
  });
</script>

{#if open}
  <!-- svelte-ignore a11y_no_static_element_interactions -->
  <!-- svelte-ignore a11y_click_events_have_key_events -->
  <div class="scrim" onclick={onclose} oncontextmenu={(e) => (e.preventDefault(), onclose())}></div>
  <div
    bind:this={pop}
    class="pop"
    role="menu"
    tabindex="-1"
    style:top="{pos.top}px"
    style:left="{pos.left}px"
    onkeydown={(e) => e.key === "Escape" && onclose()}
  >
    {@render children()}
  </div>
{/if}

<style>
  .scrim {
    position: fixed;
    inset: 0;
    z-index: 80;
  }
  .pop {
    position: fixed;
    z-index: 81;
    min-width: 200px;
    max-width: min(320px, calc(100vw - 16px));
    background: var(--bg);
    border: 1px solid var(--line);
    border-radius: 12px;
    box-shadow: var(--shadow);
    padding: 6px;
    display: flex;
    flex-direction: column;
    animation: pop 0.12s ease-out;
  }
  .pop :global(button) {
    text-align: left;
    padding: 9px 12px;
    border-radius: 8px;
    font-size: calc(14rem / 15);
  }
  .pop :global(button:hover) {
    background: var(--bg-hover);
  }
  :global(:root.compact) .pop :global(button) {
    min-height: 44px;
  }
  .pop :global(hr) {
    border: none;
    border-top: 1px solid var(--line);
    margin: 4px 0;
  }
  @keyframes pop {
    from {
      opacity: 0;
      transform: translateY(-4px);
    }
  }
</style>
