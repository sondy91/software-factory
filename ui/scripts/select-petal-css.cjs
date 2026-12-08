// Keep the upstream token layer and rules for the component families we use.
// This generated derivative preserves the source package unchanged for upgrades.
const fs = require('node:fs');
const postcss = require('postcss');
const css = postcss.parse(fs.readFileSync('vendor/petal_components/assets/default.css', 'utf8'));
const families = ['pc-badge', 'pc-button', 'pc-spinner', 'pc-text-input', 'pc-select', 'pc-chat', 'pc-alert-dialog', 'pc-progress', 'pc-command', 'pc-kbd', 'pc-combo-box', 'pc-toast', 'pc-data-table', 'pc-table', 'pc-pagination', 'pc-skeleton', 'pc-context-menu', 'pc-dropdown', 'pc-popover', 'pc-resizable', 'pc-tree'];
css.walkRules(rule => {
  let parent = rule.parent;
  while (parent) {
    if (parent.type === 'atrule' && /keyframes$/.test(parent.name)) return;
    parent = parent.parent;
  }
  if (!families.some(family => rule.selector.includes('.' + family))) rule.remove();
});
css.walkComments(comment => comment.remove());
fs.writeFileSync('packages/liveforge_ui/assets/css/petal-upstream.css', '/* Generated subset of Petal Components 4.18.0 (MIT). See vendor/petal_components/LICENSE.md. */\n' + css.toString());
