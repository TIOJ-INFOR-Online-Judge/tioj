// A checked box bans the compiler: show it red with an X, and an allowed one green with a check mark.
export function buttonCheckboxSetup() {
  $('.button-checkbox').each(function () {
    const $button = $(this).find('button');
    const $checkbox = $(this).find('input:checkbox');
    const $icon = $('<i class="state-icon"></i>');
    $button.prepend($icon, ' ');

    function updateDisplay() {
      const banned = $checkbox.is(':checked');
      $icon.attr('class', 'state-icon bi ' + (banned ? 'bi-x-square' : 'bi-check-square'));
      $button.toggleClass('btn-danger', banned).toggleClass('btn-success', !banned);
    }

    $button.on('click', function () {
      $checkbox.prop('checked', !$checkbox.is(':checked'));
      $checkbox.triggerHandler('change');
    });
    $checkbox.on('change', updateDisplay);
    updateDisplay();
  });
}
