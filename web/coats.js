// Coat and eye colours for cat.js, as plain global constants.
'use strict';
// Coats, drawn from real cats but drawn the way the black one is: flat fills with crisp edges,
// a few bold markings instead of texture, one outline colour (`rim`) round the whole cat and a
// warmer shade of it (`ink`, `arm`) for the lines inside. Each has its own nose, inner ear, muzzle
// and bib colours, and the `eye` it most often has. `tabby` lists the stripe colour for coats that
// can be striped, and `striped` ones wear the stripes unless the pattern is set to solid. `point`
// and `points` give the dark mask, ears, legs and tail of colourpoint breeds, and `ears` scales the
// ears. `cheek` is a faint pink flush on the pale coats (dark fur would only muddy it). `shade` is
// the soft volume shading of the 3D style; black stays a flat silhouette like the reference.
const COATS = {
  black: { fur: '#161616', ink: '#151515', rim: '#f6f3e8', arm: '#8a8984', paw: '#1d1d1c', toe: '#4a4a46', whisker: '#dedcd4', eye: 'gold',
    lid: '#e4c25a', shade: 0.2, shape: 'wedge' },
  tuxedo: { fur: '#1a1a1a', ink: '#151515', lid: '#e4c25a', rim: '#f6f3e8', arm: '#8a8984', paw: '#f8f7f2', toe: '#bcbab2', whisker: '#e8e6de', eye: 'green',
    light: '#f8f7f2', muzzle: 1, tuxedo: 1, nose: '#e7a0a0', mouth: '#9a8f88', inner: '#3a2e2e', innerAmt: 1, shade: 0.25, shape: 'wedge' },
  orange: { fur: '#ee9a4d', ink: '#b86a2e', lid: '#8a4a1f', rim: '#fff8ea', arm: '#c47a3a', paw: '#fff6e8', toe: '#e6bf98', whisker: '#fffaf0', eye: 'green',
    light: '#fff1dc', muzzle: 1, bib: 1, nose: '#ef8a80', mouth: '#a5643a', inner: '#f7b9a8', innerAmt: 1, shade: 0.55,
    tabby: '#d0752f', striped: true, cheek: 0.3, shape: 'round' },
  // Russian Blue-inspired cool slate blue with a subtle silver-lit coat and restrained shading.
  grey: { fur: '#8b8f93', ink: '#666a6e', lid: '#3a3d40', rim: '#f4f4f1', arm: '#717579', paw: '#f1f1ee', toe: '#c6c8ca', whisker: '#f2f1ee', eye: 'green',
    light: '#cbd4de', muzzle: 1, bib: 0.55, nose: '#687887', mouth: '#526273', inner: '#c7aeb5', innerAmt: 0.9, shade: 0.34,
    tabby: '#657589', cheek: 0.18, shape: 'round' },
  white: { fur: '#fbf9f3', ink: '#b3a594', lid: '#8a7f72', rim: '#8f7f6e', arm: '#bdb09f', paw: '#fbf9f3', toe: '#e6cfc8', whisker: '#b6ada0', eye: 'blue',
    nose: '#ee9a9e', mouth: '#c49a92', inner: '#f3bcbe', innerAmt: 1, shade: 0.48, cheek: 0.4, shape: 'round' },
  calico: { fur: '#fbf8f1', ink: '#b3a594', lid: '#6e5a4e', rim: '#8f7f6e', arm: '#bdb09f', paw: '#fbf8f1', toe: '#e6cfc8', whisker: '#b6ada0', eye: 'gold',
    patchA: '#ee9c4f', patchB: '#3a302b', calico: 1, nose: '#f0a09a', mouth: '#b08a80', inner: '#f4bab4', innerAmt: 1, shade: 0.5, cheek: 0.35, shape: 'wedge' },
  // Seal point: cream body, dark brown mask, ears, boots and tail, each with a clean edge.
  siamese: { fur: '#f3e8d6', ink: '#a48b76', rim: '#8f7a66', arm: '#a48b76', paw: '#5e4436', toe: '#3e2c23', pad: '#2f211b', whisker: '#f3ece0', eye: 'blue',
    point: '#3a2a20', points: 1, nose: '#2a1c14', mouth: '#1e130c', inner: '#6e5344', innerAmt: 1, shade: 0.45, shape: 'wedgeWide' },
  // Seal bicolour: softer points, white inverted V on the face, white chest and mitts.
  ragdoll: { fur: '#f6efe4', ink: '#ab9583', rim: '#8f7f6e', arm: '#ab9583', paw: '#fdfbf7', toe: '#ddd2c6', whisker: '#cfc4b6', eye: 'blue',
    point: '#6b4d3c', points: 1, light: '#fdfbf7', muzzle: 1, tuxedo: 1, bib: 1, nose: '#7a5c50', mouth: '#5e4638', inner: '#a8806f', innerAmt: 1, shade: 0.5,
    cheek: 0.3, shape: 'wedgeWide' },
  // Devon rex: big low-set ears and big eyes, here in a soft lilac.
  devon: { fur: '#c8b39a', ink: '#8f7c66', lid: '#5b4f42', rim: '#fbf8f4', arm: '#98836c', paw: '#f2ece4', toe: '#cdc0b2', whisker: '#fbf8f4', eye: 'gold',
    light: '#ece3d6', muzzle: 1, nose: '#d8a596', mouth: '#7f6f60', inner: '#e8bcb0', innerAmt: 1, shade: 0.5, cheek: 0.35, shape: 'devon' },
  // American shorthair: silver with black tabby stripes.
  silver: { fur: '#cfd4d9', ink: '#878d94', lid: '#3f444a', rim: '#fbfbf8', arm: '#8a9097', paw: '#f3f4f4', toe: '#bcc2c8', whisker: '#fbfbf8', eye: 'green',
    light: '#f3f4f4', muzzle: 1, bib: 0.8, nose: '#d79395', mouth: '#6c7279', inner: '#eebcc0', innerAmt: 1, shade: 0.55,
    tabby: '#50555c', striped: true, cheek: 0.3, shape: 'round' },
  // Chinese li hua: brown mackerel tabby.
  lihua: { fur: '#b8925f', ink: '#6e5334', lid: '#3a2c1e', rim: '#fff8ec', arm: '#7c5f3e', paw: '#f4ecdd', toe: '#d6c2a2', whisker: '#fff8ec', eye: 'green',
    light: '#f3ebda', muzzle: 1, bib: 0.85, nose: '#8a6248', mouth: '#4a3826', inner: '#dfa892', innerAmt: 1, shade: 0.55,
    tabby: '#3f2f1e', striped: true, cheek: 0.25, shape: 'round' },
  // Maine Coon: warm brown mackerel tabby with a broad muzzle, pale chest and a fluffy ruff.
  maine: { fur: '#a9a9a4', ink: '#6f6f68', lid: '#3a3a34', rim: '#fbfbf7', arm: '#7d7d75', paw: '#f5f4ef', toe: '#c7c6bf',
    whisker: '#f6f5ef', eye: 'green', light: '#efeee8', muzzle: 1.15, bib: 0.9, nose: '#c98a80', mouth: '#5e5650',
    inner: '#d8a8a3', innerAmt: 1, shade: 0.5, tabby: '#55564f', striped: true, cheek: 0.22, ears: 1.15, muzzleW: 1,
    tuft: '#3b3b36', shape: 'maine' },
};
const EYES = { gold: '#dcb64a', green: '#93c255', blue: '#6eb2e6', amber: '#e59a32', copper: '#d9792f' };
