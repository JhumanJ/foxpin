<script setup>
import { ref } from 'vue'
import BaseButton from './BaseButton.vue'
import CheckGlyph from './CheckGlyph.vue'
const count = ref(0), menu = ref(false)
</script>
<template>
  <section id="actions">
    <BaseButton data-testid="publish" label="Publier" @click="count++" />
    <BaseButton data-testid="preview" label="Publier" @click="count++">
      <template #icon><CheckGlyph /></template>
      Publier aussi
    </BaseButton>
    <button id="options" @click="menu = !menu">Options</button>
    <output id="count">{{ count }}</output>
    <Teleport to="body">
      <nav v-if="menu" id="popover"><button role="menuitem" id="rename">Renommer</button></nav>
    </Teleport>
  </section>
</template>
