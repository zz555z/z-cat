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
  black: { fur: '#151515', ink: '#151515', rim: '#f6f3e8', arm: '#8a8984', paw: '#1d1d1c', toe: '#4a4a46', whisker: '#dedcd4', eye: 'gold' },
  tuxedo: { fur: '#1a1a1a', ink: '#151515', lid: '#e4c25a', rim: '#f6f3e8', arm: '#8a8984', paw: '#f8f7f2', toe: '#bcbab2', whisker: '#e8e6de', eye: 'green',
    light: '#f8f7f2', muzzle: 1, tuxedo: 1, nose: '#e7a0a0', mouth: '#9a8f88', inner: '#3a2e2e', innerAmt: 1, shade: 0.25 },
  orange: { fur: '#f2a65e', ink: '#b86f33', lid: '#8a4a1f', rim: '#fff8ea', arm: '#c47a3a', paw: '#fff6e8', toe: '#e6bf98', whisker: '#fffaf0', eye: 'green',
    light: '#fff1dc', muzzle: 1, bib: 1, nose: '#ef8a80', mouth: '#a5643a', inner: '#f7b9a8', innerAmt: 1, shade: 0.55,
    tabby: '#d0752f', striped: true, cheek: 0.3 },
  // Russian Blue-inspired cool slate blue with a subtle silver-lit coat and restrained shading.
  grey: { fur: '#78899b', ink: '#5c6c7e', lid: '#354453', rim: '#f4f4f1', arm: '#607286', paw: '#f1f1ed', toe: '#c4cbd1', whisker: '#f4f3ef', eye: 'green',
    light: '#cbd4de', muzzle: 1, bib: 0.55, nose: '#687887', mouth: '#526273', inner: '#c7aeb5', innerAmt: 0.9, shade: 0.34,
    tabby: '#657589', cheek: 0.18 },
  white: { fur: '#fbf9f3', ink: '#b3a594', lid: '#8a7f72', rim: '#8f7f6e', arm: '#bdb09f', paw: '#fbf9f3', toe: '#e6cfc8', whisker: '#b6ada0', eye: 'blue',
    nose: '#f29ca0', mouth: '#c99c94', inner: '#f7bfc2', innerAmt: 1, shade: 0.5, cheek: 0.4 },
  calico: { fur: '#fbf8f1', ink: '#b3a594', lid: '#6e5a4e', rim: '#8f7f6e', arm: '#bdb09f', paw: '#fbf8f1', toe: '#e6cfc8', whisker: '#b6ada0', eye: 'gold',
    patchA: '#ee9c4f', patchB: '#3a302b', calico: 1, nose: '#f0a09a', mouth: '#b08a80', inner: '#f4bab4', innerAmt: 1, shade: 0.5, cheek: 0.35 },
  // Seal point: cream body, dark brown mask, ears, boots and tail, each with a clean edge.
  siamese: { fur: '#f3e8d6', ink: '#a48b76', rim: '#8f7a66', arm: '#a48b76', paw: '#5e4436', toe: '#3e2c23', pad: '#2f211b', whisker: '#f3ece0', eye: 'blue',
    point: '#5a3f31', points: 1, nose: '#2f211b', mouth: '#24180f', inner: '#7a5c4c', innerAmt: 1, shade: 0.45 },
  // Seal bicolour: softer points, white inverted V on the face, white chest and mitts.
  ragdoll: { fur: '#f6efe4', ink: '#ab9583', rim: '#8f7f6e', arm: '#ab9583', paw: '#fdfbf7', toe: '#ddd2c6', whisker: '#cfc4b6', eye: 'blue',
    point: '#7a5a48', points: 1, light: '#fdfbf7', muzzle: 1, tuxedo: 1, bib: 1, nose: '#ec9fa0', mouth: '#a07e70', inner: '#a8806f', innerAmt: 1, shade: 0.5,
    cheek: 0.3 },
  // Devon rex: big low-set ears and big eyes, here in a soft lilac.
  devon: { fur: '#c6b8c3', ink: '#8f808b', lid: '#5b5156', rim: '#fbf9f6', arm: '#94858f', paw: '#f2edf0', toe: '#cdc2c8', whisker: '#fbf9f6', eye: 'gold',
    light: '#e6dde3', muzzle: 1, ears: 1.45, nose: '#e0a0a8', mouth: '#7f7479', inner: '#f2bcc6', innerAmt: 1, shade: 0.5, cheek: 0.35 },
  // American shorthair: silver with black tabby stripes.
  silver: { fur: '#cfd4d9', ink: '#878d94', lid: '#3f444a', rim: '#fbfbf8', arm: '#8a9097', paw: '#f3f4f4', toe: '#bcc2c8', whisker: '#fbfbf8', eye: 'green',
    light: '#f3f4f4', muzzle: 1, bib: 0.8, nose: '#d79395', mouth: '#6c7279', inner: '#eebcc0', innerAmt: 1, shade: 0.55,
    tabby: '#50555c', striped: true, cheek: 0.3 },
  // Chinese li hua: brown mackerel tabby.
  lihua: { fur: '#c29c6c', ink: '#80623f', lid: '#3d2f22', rim: '#fff8ec', arm: '#86684a', paw: '#f2e9d8', toe: '#d2bd9c', whisker: '#fff8ec', eye: 'green',
    light: '#f0e5d0', muzzle: 1, bib: 0.7, nose: '#c27a66', mouth: '#5e4836', inner: '#e2ad98', innerAmt: 1, shade: 0.55,
    tabby: '#6b5038', striped: true, cheek: 0.25 },
};
const EYES = { gold: '#dcb64a', green: '#93c255', blue: '#6eb2e6', amber: '#e59a32', copper: '#d9792f' };
