var immediateToggle = function(e) {
  if (!this.classList.contains('d-none')) {
    $(e.target).toggle();
  } else {
    e.preventDefault();
  }
};

var noPropagate = function(e) {
  e.stopPropagation();
};

$(function() {
  $('.collapse-no-anim.collapse').on('hide.bs.collapse show.bs.collapse', immediateToggle);
  return $('.collapse-no-anim.collapse').on('hidden.bs.collapse shown.bs.collapse', noPropagate);
});
