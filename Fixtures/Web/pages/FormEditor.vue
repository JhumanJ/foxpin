<script setup>
import PublishActions from '../components/PublishActions.vue'
</script>
<template>
  <main>
    <small>FOXPIN / RECETTE LOCALE</small>
    <h1>Éditeur de formulaire</h1>
    <p>Visez la première icône. Le compteur doit rester à zéro.</p>
    <PublishActions />
    <article id="destination">Destination du déplacement</article>
    <section class="pair"><button>Action</button><button>Action</button></section>
    <section><input placeholder="Champ protégé" type="password"><div contenteditable>Édition privée</div></section>
    <div id="shadow"></div>
    <iframe title="Cadre local" id="frame" srcdoc="<button id='inside'>Détail</button>"></iframe>
    <iframe title="Cadre isolé" id="isolated" sandbox srcdoc="<button>Isolé</button>"></iframe>
    <section class="below"><button id="scroll-button">Suite</button></section>
  </main>
</template>
