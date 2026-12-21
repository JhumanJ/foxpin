<script setup>
defineProps({ label: String })
</script>
<template>
  <button :aria-label="label">
    <slot name="icon">
    <svg viewBox="0 0 24 24" width="24" height="24" aria-hidden="true">
      <path d="M1 1h22v22H1z" fill="#ffffff"/>
      <path d="M5 12l5 5L19 7" fill="none" stroke="#a92408" stroke-width="2.5"/>
    </svg>
    </slot>
    <slot>{{ label }}</slot>
  </button>
</template>
