// XMoto.js on a phone or a tablet (index.html): the game fills the screen,
// in landscape, with touch controls (TouchControls, in the game).
//
// - detected by a touch screen without a mouse (?mobile=true or false to
//   force it): the class "mobile" on <html> hides the rest of the page;
// - the game takes the size of the screen. When the page stays upright
//   (portrait: a phone that doesn't turn, or locked), the game is turned a
//   quarter (class "mobile-turned"): turning the phone shows it the right
//   way, the touch controls follow (elementFromPoint);
// - the browsers only go fullscreen (and lock the landscape, Android) after a
//   tap: "Tap to play" over the game, the level starts again from there;
// - installed on the home screen (manifest.json, the apple-* tags of
//   index.html): opened fullscreen (class "mobile-app"), no fullscreen to ask,
//   only the landscape; opened "standalone" (a shortcut: the status bar
//   stays), the tap asks the fullscreen too;
// - the game is drawn under the cutout of the camera too (viewport-fit=cover:
//   no black band; nothing is moved out of it for now);
// - the sound has a bigger buffer (no crackles: the AudioContext of the page).
(function() {
  var XMotoMobile = window.XMotoMobile = {
    enabled:   false,
    turned:    false, // the page is upright: the game is turned
    installed: false, // opened from the home screen
    app_fullscreen: false, // (installed, and opened fullscreen)

    // Called in the <head>: the layout is ready before the page shows
    setup: function() {
      var param = (location.search.match(/[?&]mobile=(true|false)/) || [])[1];
      var touch = window.matchMedia && matchMedia('(pointer: coarse)').matches && matchMedia('(hover: none)').matches;
      this.enabled = param ? param === 'true' : !!touch;
      if (!this.enabled) return;

      var display = function(mode) { return window.matchMedia && matchMedia('(display-mode: ' + mode + ')').matches; };
      this.app_fullscreen = display('fullscreen');
      this.installed      = this.app_fullscreen || display('standalone') || navigator.standalone === true;
      document.documentElement.classList.add('mobile');
      document.documentElement.classList.toggle('mobile-app', this.app_fullscreen);
      var viewport = document.querySelector('meta[name=viewport]') || document.head.appendChild(document.createElement('meta'));
      viewport.name    = 'viewport';
      viewport.content = 'width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover';
      document.addEventListener('gesturestart', function(event) { event.preventDefault(); }); // (iOS: no pinch zoom)

      // The sound (the AudioContext of the page: pixi-sound's, created when it
      // loads, after this; the engine of the bike plays in it too): a phone
      // busy drawing the game is sometimes late to fill a small output buffer,
      // and it crackles (even the music alone: tried with music.html, branch
      // sound-investigation). A bigger buffer: Chrome takes latencyHint (80ms;
      // "playback" is 240ms there: the sounds come late); Firefox ignores it,
      // but at 44.1kHz (the files, not the 48kHz of the phone) it converts the
      // sound with its own bigger buffer (80ms instead of 28ms)
      var Native = window.AudioContext || window.webkitAudioContext;
      if (Native) {
        var Context = function(options) { return new Native(options || { latencyHint: 0.08, sampleRate: 44100 }); };
        Context.prototype = Native.prototype;
        window.AudioContext = Context;
        if (window.webkitAudioContext) window.webkitAudioContext = Context;
      }

      var self = this, layout = function() { self.layout(); };
      window.addEventListener('resize', layout);
      window.addEventListener('orientationchange', function() { layout(); setTimeout(layout, 300); });
      if (window.visualViewport) visualViewport.addEventListener('resize', layout);
      // (the page changes size without a "resize" in some cases: observed too)
      if (window.ResizeObserver) new ResizeObserver(layout).observe(document.documentElement);
      document.addEventListener('focusout', function() { setTimeout(layout, 50); }); // (the keyboard closed)
      document.addEventListener('fullscreenchange', layout);
      document.addEventListener('webkitfullscreenchange', layout);
      this.layout();
    },

    // The size of the game (CSS variables of <html>): the screen, or the
    // screen turned when the page is upright. The game fits itself to it
    // (Level#fit_fullscreen, on the event "xmoto-layout")
    layout: function() {
      var width = window.innerWidth, height = window.innerHeight;
      if (!width || !height) return;
      // (the keyboard of the filter of the levels shrinks the window: the
      // layout waits)
      var focused = document.activeElement;
      if (focused && /^(INPUT|TEXTAREA)$/.test(focused.tagName) && this.width) return;
      var turned = height > width;
      var root   = document.documentElement;
      root.classList.toggle('mobile-turned', turned);
      // (fullscreen: no button to leave it, the back of the phone does; the
      // button only comes back to return to it)
      root.classList.toggle('mobile-fullscreen', !!(document.fullscreenElement || document.webkitFullscreenElement));
      root.style.setProperty('--mobile-width',  (turned ? height : width) + 'px');
      root.style.setProperty('--mobile-height', (turned ? width : height) + 'px');
      var changed = turned !== this.turned || width !== this.width || height !== this.height;
      this.turned = turned; this.width = width; this.height = height;
      if (changed) window.dispatchEvent(new Event('xmoto-layout'));
    },

    // "Tap to play" over the game: the tap goes fullscreen (the whole page,
    // with the controls and the list of levels) and locks the landscape
    // where the browser can (Android), then on_start()
    show_start: function(container, on_start) {
      var start = document.createElement('div');
      start.className = 'mobile-start';
      start.innerHTML =
        '<div class="ms-title">X-Moto</div>' +
        '<button class="ms-play" type="button">' +
          '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M8 5.5v13l10.5-6.5z" fill="currentColor"/></svg>' +
        '</button>' +
        '<div class="ms-tap">Tap to play</div>';
      container.appendChild(start);

      var self = this;
      start.addEventListener('click', function() {
        self.fullscreen();
        start.classList.add('ms-hidden');
        setTimeout(function() { start.remove(); }, 400);
        on_start();
      });
    },

    fullscreen: function() {
      var root    = document.documentElement;
      var request = root.requestFullscreen || root.webkitRequestFullscreen;
      var lock = function() {
        if (screen.orientation && screen.orientation.lock) screen.orientation.lock('landscape').catch(function() {});
      };
      if (this.app_fullscreen || !request || document.fullscreenElement || document.webkitFullscreenElement) return lock();
      try {
        var result = request.call(root, { navigationUI: 'hide' });
        if (result && result.then) result.then(lock, function() {}); else lock();
      } catch (error) {}
    }
  };

  XMotoMobile.setup();
})();
