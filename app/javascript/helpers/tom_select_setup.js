import TomSelect from 'tom-select';

export function tomSelectSetup(root = document) {
  root.querySelectorAll('select.form-select:not(.tomselected)').forEach(el => new TomSelect(el, {
    maxOptions: null,
    ...(el.dataset.search ? { plugins: ['dropdown_input'] } : { controlInput: null }),
  }));
}

document.addEventListener('DOMContentLoaded', () => tomSelectSetup());
$(document).on('nested:fieldAdded', event => tomSelectSetup(event.field[0]));
