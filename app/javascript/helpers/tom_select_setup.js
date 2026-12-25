import TomSelect from 'tom-select';

export function tomSelectSetup(root = document) {
  root.querySelectorAll('select.form-select:not(.tomselected)').forEach(el => {
    const options = el.multiple
      ? {
          create: false,
          // Refresh local options before Enter can select a stale suggestion.
          refreshThrottle: 0,
          hidePlaceholder: true,
          plugins: { remove_button: { title: 'Remove this filter' } },
        }
      : {
          maxOptions: null,
          ...(el.dataset.search === 'true' ? { plugins: ['dropdown_input'] } : { controlInput: null }),
        };
    new TomSelect(el, options);
  });
}

document.addEventListener('DOMContentLoaded', () => tomSelectSetup());
$(document).on('nested:fieldAdded', event => tomSelectSetup(event.field[0]));
