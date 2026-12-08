(() => {
  const normalize = value => value === "light" ? "light" : "dark";
  function update() {
    const theme = normalize(localStorage.getItem("theme"));
    document.documentElement.dataset.theme = theme;
    document.querySelector('meta[name="theme-color"]').content = theme === "dark" ? "#16181D" : "#FFFFFF";
  }
  window.addEventListener("storage", update);
  window.setTheme = preference => { localStorage.setItem("theme", normalize(preference)); update(); };
  update();
})();
