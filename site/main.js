(function () {
  "use strict";
  var lang = document.documentElement.lang === "es" ? "es" : "en";
  var reduce = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  function setHref(ids, url) {
    ids.forEach(function (id) {
      var el = document.getElementById(id);
      if (el) el.href = url;
    });
  }

  /* Latest release from GitHub */
  try {
    fetch("https://api.github.com/repos/santiagofr1/Vynote/releases/latest", {
      headers: { Accept: "application/vnd.github+json" }
    })
      .then(function (r) { return r.ok ? r.json() : null; })
      .then(function (rel) {
        if (!rel || !Array.isArray(rel.assets)) return;
        function find(re) {
          for (var i = 0; i < rel.assets.length; i++) {
            if (re.test(rel.assets[i].name)) return rel.assets[i].browser_download_url;
          }
          return null;
        }
        var apk = find(/^Vynote-v[\d.]+\.apk$/);
        var foss = find(/-foss\.apk$/);
        var win = find(/-windows-setup\.exe$/);
        var deb = find(/_amd64\.deb$/);
        if (apk) setHref(["dl-android", "dl-android-2"], apk);
        if (win) setHref(["dl-windows", "dl-windows-2"], win);
        if (deb) setHref(["dl-linux", "dl-linux-2"], deb);
        if (foss) setHref(["dl-foss"], foss);
        else {
          var f = document.getElementById("foss-note");
          if (f) f.hidden = true;
        }
        var v = document.getElementById("version");
        if (v && rel.tag_name) {
          v.textContent = (lang === "es" ? "Última versión: " : "Latest version: ") + rel.tag_name;
        }
      })
      .catch(function () {});
  } catch (e) {}

  /* Copy button */
  var btn = document.getElementById("copy-btn");
  var code = document.getElementById("apt-code");
  if (btn && code) {
    btn.addEventListener("click", function () {
      try {
        navigator.clipboard.writeText(code.textContent).then(function () {
          btn.textContent = btn.getAttribute("data-done");
          setTimeout(function () { btn.textContent = btn.getAttribute("data-copy"); }, 2000);
        }).catch(function () {});
      } catch (e) {}
    });
  }

  /* Videos: pause off-screen; no autoplay under reduced motion */
  function initVideo(video) {
    var play = video.parentNode.querySelector(".play");
    if (reduce) {
      video.removeAttribute("autoplay");
      video.pause();
      if (play) {
        play.hidden = false;
        play.addEventListener("click", function () {
          play.hidden = true;
          video.play().catch(function () {});
        });
      }
      return;
    }
    if ("IntersectionObserver" in window) {
      new IntersectionObserver(function (entries) {
        entries.forEach(function (en) {
          if (en.isIntersecting) video.play().catch(function () {});
          else video.pause();
        });
      }, { threshold: 0.15 }).observe(video);
    }
  }
  Array.prototype.forEach.call(document.querySelectorAll(".screen video"), initVideo);

  /* Current section in the nav */
  var links = document.querySelectorAll(".top nav a[data-sec]");
  if (links.length && "IntersectionObserver" in window) {
    var map = {};
    Array.prototype.forEach.call(links, function (a) { map[a.getAttribute("data-sec")] = a; });
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (en) {
        if (!en.isIntersecting) return;
        Array.prototype.forEach.call(links, function (a) { a.classList.remove("is-current"); });
        var a = map[en.target.id];
        if (a) a.classList.add("is-current");
      });
    }, { rootMargin: "-40% 0px -55% 0px" });
    Object.keys(map).forEach(function (id) {
      var s = document.getElementById(id);
      if (s) io.observe(s);
    });
    /* clear mark when in a section without a nav link */
    ["top", "solves", "screens"].forEach(function (id) {
      var s = id === "top" ? document.querySelector(".hero") : document.getElementById(id);
      if (!s) return;
      new IntersectionObserver(function (entries) {
        entries.forEach(function (en) {
          if (en.isIntersecting) Array.prototype.forEach.call(links, function (a) { a.classList.remove("is-current"); });
        });
      }, { rootMargin: "-40% 0px -55% 0px" }).observe(s);
    });
  }
})();
