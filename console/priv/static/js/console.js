document.addEventListener("keydown", function (event) {
  var row = event.target.closest ? event.target.closest("[data-run-row]") : null;
  if (!row) return;
  if (event.key !== "ArrowDown" && event.key !== "ArrowUp") return;
  var rows = Array.prototype.slice.call(document.querySelectorAll("[data-run-row]"));
  var index = rows.indexOf(row);
  var next = event.key === "ArrowDown" ? rows[index + 1] : rows[index - 1];
  if (next) {
    event.preventDefault();
    next.focus();
  }
});
