// The list of levels of index.html: filter by name (or number), with the best
// time of the player and the world record of each level. A click selects a
// level, a double-click (or Enter, or Open) plays it (with the ghosts of the
// world record and of the best run, as the switches of the game are). The
// play button before a time watches that run (Shift+Enter: the world record).
//
//   var picker = new LevelPicker({
//     levels:      [[number, name], ...],          // data/Levels/levels_list.json
//     records:     { 'l1.lvl': { player, time } }, // records/records.json
//     bests:       { 'l1.lvl': { time } },         // (optional) the best times of the player (LocalRecords)
//     format_time: function(hundredths) { ... },
//     choose:      function(file, mode) { ... },   // mode: 'play', 'watch' (the world record) or 'watch-best' (the best run of the player)
//     opened:      function() { ... },             // (optional) the list is shown
//     closed:      function() { ... },             // (optional) the list is hidden
//     align_with:  function() { return element },   // (optional) the list opens over it (the game): narrower, taller
//     mobile:      true,                           // (optional) a phone: a tap on a level opens it, the filter
//                                                  //   isn't focused (no keyboard), the list fills its container
//     container:   function() { return element }   // (optional) where the list is (the body by default)
//   })
//   picker.set_current('l1.lvl')
//
// The favorite levels (LevelFavorites, kept by the browser): a heart on each
// row, a heart in the filter (only the favorites).
//   picker.set_best('l1.lvl', time)
//   picker.open()
(function() {
  'use strict';

  var ICONS = {
    search: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="11" cy="11" r="7"/><path d="M20 20l-4-4"/></svg>',
    close:  '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M6 6l12 12"/><path d="M18 6L6 18"/></svg>',
    watch:  '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M8 5.5v13l11-6.5z" fill="currentColor"/></svg>',
    sort:   '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M7 10l5 5 5-5"/></svg>',
    heart:  '<svg viewBox="0 0 24 24" stroke="currentColor" stroke-width="2" stroke-linejoin="round" aria-hidden="true"><path d="M12 20.2s-7.6-4.6-9.4-9.3C1.4 7.6 3.5 4.2 7 4.2c2 0 3.6 1.1 5 3 1.4-1.9 3-3 5-3 3.5 0 5.6 3.4 4.4 6.7-1.8 4.7-9.4 9.3-9.4 9.3z"/></svg>'
  };

  // A heart clicked: it pops (a burst of red sparks and a ring) when the level
  // becomes a favorite (or the favorites are filtered), it deflates (a few
  // grey sparks falling) when it isn't anymore
  var reduced_motion = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  function heart_animation(element, favorite) {
    if (!element || !element.animate) return;
    element.animate(favorite
      ? [{ transform: 'scale(1)' }, { transform: 'scale(1.6)', offset: 0.3 }, { transform: 'scale(0.86)', offset: 0.6 },
         { transform: 'scale(1.1)', offset: 0.82 }, { transform: 'scale(1)' }]
      : [{ transform: 'scale(1)' }, { transform: 'scale(0.6)', offset: 0.4 }, { transform: 'scale(1.08)', offset: 0.75 }, { transform: 'scale(1)' }],
      { duration: favorite ? 560 : 380, easing: 'ease-out' });
    if (reduced_motion) return;

    var rect = element.getBoundingClientRect(), size = Math.max(rect.width, rect.height);
    var layer = document.createElement('div');
    layer.style.cssText = 'position: fixed; width: 0; height: 0; pointer-events: none; z-index: 1000;' +
                          'left: ' + (rect.left + rect.width / 2) + 'px; top: ' + (rect.top + rect.height / 2) + 'px';
    document.body.appendChild(layer);

    var piece = function(css) {
      var div = document.createElement('div');
      div.style.cssText = 'position: absolute; border-radius: 50%;' + css;
      layer.appendChild(div);
      return div;
    };

    // the ring
    var ring = size * (favorite ? 1.25 : 0.9);
    piece('left: ' + (-ring / 2) + 'px; top: ' + (-ring / 2) + 'px; width: ' + ring + 'px; height: ' + ring + 'px;' +
          'box-sizing: border-box; border: 2px solid ' + (favorite ? '#ff5c73' : '#c4c4c4'))
      .animate([{ transform: 'scale(0.3)', opacity: 0.9 }, { transform: 'scale(1)', opacity: 0 }],
               { duration: favorite ? 480 : 360, easing: 'cubic-bezier(0.2, 0.7, 0.3, 1)', fill: 'forwards' });

    // the sparks: around the heart (favorite), falling (no more favorite)
    var colors = favorite ? ['#e5344a', '#ff6b81', '#ffa8b8', '#ff3d5f'] : ['#c8c8c8', '#d8d8d8'];
    var count  = favorite ? 10 : 5;
    for (var i = 0; i < count; i++) {
      var dot   = favorite ? 3 + (i % 3) : 3;
      var angle = favorite ? (i / count) * 2 * Math.PI + (Math.random() - 0.5) * 0.5 : Math.PI / 2 + (i - (count - 1) / 2) * 0.45;
      var reach = size * (favorite ? 0.9 + Math.random() * 0.6 : 0.6 + Math.random() * 0.3);
      var dx = Math.cos(angle) * reach, dy = Math.sin(angle) * reach;
      piece('left: ' + (-dot / 2) + 'px; top: ' + (-dot / 2) + 'px; width: ' + dot + 'px; height: ' + dot + 'px;' +
            'background: ' + colors[i % colors.length])
        .animate([{ transform: 'translate(0, 0) scale(1)', opacity: 1 },
                  { transform: 'translate(' + dx + 'px, ' + dy + 'px) scale(' + (favorite ? 0.2 : 0.6) + ')', opacity: 0 }],
                 { duration: (favorite ? 520 : 420) + Math.random() * 180, delay: favorite ? 60 : 0,
                   easing: 'cubic-bezier(0.15, 0.75, 0.35, 1)', fill: 'forwards' });
    }
    setTimeout(function() { layer.remove(); }, 900);
  }

  // ... and chimes: 3 bright notes going up (favorite), 2 soft notes going
  // down (no more favorite). Web Audio, no file to load
  var audio_context = null;

  // (null: no Web Audio, or the sound button of the game is off: Sounds.muted).
  // The AudioContext of the game (pixi-sound's): one for the page, a second
  // one is a second stream of sound on a phone, and they crackle
  function sound_context() {
    var AudioContext = window.AudioContext || window.webkitAudioContext;
    if (!AudioContext) return null;
    try { if (localStorage.getItem('xmoto-js-original-muted') === 'true') return null; } catch (e) {}
    try {
      var game = window.PIXI && PIXI.sound && !PIXI.sound.useLegacy && PIXI.sound.context && PIXI.sound.context.audioContext;
      audio_context = audio_context || game || new AudioContext();
      if (audio_context.state === 'suspended') audio_context.resume();
      return audio_context;
    } catch (e) { return null; }
  }

  function heart_sound(favorite) {
    if (!sound_context()) return;
    try {
      var start  = audio_context.currentTime + 0.01;
      var output = audio_context.createGain();
      output.gain.value = favorite ? 0.16 : 0.12;
      output.connect(audio_context.destination);

      var notes = favorite ? [[880, 0], [1318.5, 0.07], [1760, 0.14]] : [[659.3, 0], [493.9, 0.09]];
      notes.forEach(function(note) {
        var time = start + note[1], length = favorite ? 0.42 : 0.26;
        [[1, 1], [2, 0.18]].forEach(function(partial) { // (the note and a soft octave: a bell)
          var oscillator = audio_context.createOscillator(), gain = audio_context.createGain();
          oscillator.type = favorite ? 'triangle' : 'sine';
          oscillator.frequency.value = note[0] * partial[0];
          gain.gain.setValueAtTime(0.0001, time);
          gain.gain.exponentialRampToValueAtTime(partial[1], time + 0.008);
          gain.gain.exponentialRampToValueAtTime(0.0001, time + length);
          oscillator.connect(gain);
          gain.connect(output);
          oscillator.start(time);
          oscillator.stop(time + length + 0.02);
        });
      });
    } catch (e) {}
  }

  // The arrows of the game (previous / next level): the click of the buttons
  // of X-Moto (Button1, UIButton::mouseLUp)
  var button_sound = null; // (the decoding of Button1.ogg)

  function switch_sound() {
    var context = sound_context();
    if (!context) return;
    try {
      button_sound = button_sound || fetch('data/Sounds/Button1.ogg')
        .then(function(response) { return response.arrayBuffer(); })
        .then(function(data) { return new Promise(function(resolve, reject) { context.decodeAudioData(data, resolve, reject); }); })
        .catch(function() { return null; });
      button_sound.then(function(buffer) {
        if (!buffer) return;
        var source = context.createBufferSource(), gain = context.createGain();
        source.buffer = buffer;
        gain.gain.value = 0.5;
        source.connect(gain);
        gain.connect(context.destination);
        source.start();
      });
    } catch (e) {}
  }

  // ... and when there's no level that way (the end of the list): a soft
  // low "bonk", 2 notes going down
  function no_level_sound() {
    var context = sound_context();
    if (!context) return;
    try {
      var start = context.currentTime + 0.01;
      [[196, 0], [146.8, 0.1]].forEach(function(note) {
        var time = start + note[1], oscillator = context.createOscillator(), gain = context.createGain();
        oscillator.type = 'triangle';
        oscillator.frequency.setValueAtTime(note[0], time);
        oscillator.frequency.exponentialRampToValueAtTime(note[0] * 0.85, time + 0.12);
        gain.gain.setValueAtTime(0.0001, time);
        gain.gain.exponentialRampToValueAtTime(0.3, time + 0.01);
        gain.gain.exponentialRampToValueAtTime(0.0001, time + 0.14);
        oscillator.connect(gain);
        gain.connect(context.destination);
        oscillator.start(time);
        oscillator.stop(time + 0.16);
      });
    } catch (e) {}
  }

  // The favorite levels, kept by the browser (apart from the other versions
  // of the site). A change sends "xmoto-favorites" ({ file, favorite }) on window.
  // A browser that never had favorites starts with one (the first level of a
  // first visit, index.html), to show the feature: removed, it stays removed
  var FAVORITES_KEY = 'xmoto-js-original-favorites';
  var FIRST_FAVORITES = ['l943.lvl'];
  var LevelFavorites = {
    files: null,
    load: function() {
      if (!this.files) {
        var list = [];
        try {
          var saved = localStorage.getItem(FAVORITES_KEY);
          if (saved === null) localStorage.setItem(FAVORITES_KEY, saved = JSON.stringify(FIRST_FAVORITES));
          list = JSON.parse(saved) || [];
        } catch (e) { list = []; }
        this.files = {};
        list.forEach(function(file) { this.files[file] = true; }, this);
      }
      return this.files;
    },
    has: function(file) { return !!this.load()[file]; },
    count: function() { return Object.keys(this.load()).length; },
    // element: the heart clicked (animated, with a sound)
    toggle: function(file, element) {
      var files = this.load(), favorite = !files[file];
      if (element) {
        heart_animation(element, favorite);
        heart_sound(favorite);
      }
      if (favorite) files[file] = true; else delete files[file];
      try { localStorage.setItem(FAVORITES_KEY, JSON.stringify(Object.keys(files))); } catch (e) {}
      window.dispatchEvent(new CustomEvent('xmoto-favorites', { detail: { file: file, favorite: favorite } }));
      return favorite;
    },
    icon: ICONS.heart
  };
  window.LevelFavorites = LevelFavorites;

  var ROW_HEIGHT   = 30;  // (style.css: .lp-row)
  var FILTER_DELAY = 100; // ms without typing before the list is filtered

  var escape_html = function(text) {
    return String(text).replace(/[&<>"']/g, function(c) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
    });
  };

  // Text without case and accents ("jÄnii" => "janii"), with the position in
  // the original text of each character (to highlight the matches)
  var fold = function(text) {
    var folded = '', map = [];
    for (var i = 0; i < text.length; i++) {
      var f = text[i].normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase();
      for (var j = 0; j < f.length; j++) { folded += f[j]; map.push(i); }
    }
    return { folded: folded, map: map };
  };

  // The text with the ranges [start, end[ in <mark>
  var highlight = function(text, ranges) {
    if (!ranges.length) return escape_html(text);
    ranges.sort(function(a, b) { return a[0] - b[0]; });
    var merged = [ranges[0].slice()];
    for (var i = 1; i < ranges.length; i++) {
      var last = merged[merged.length - 1];
      if (ranges[i][0] <= last[1]) last[1] = Math.max(last[1], ranges[i][1]);
      else merged.push(ranges[i].slice());
    }
    var html = '', at = 0;
    merged.forEach(function(r) {
      html += escape_html(text.slice(at, r[0])) + '<mark>' + escape_html(text.slice(r[0], r[1])) + '</mark>';
      at = r[1];
    });
    return html + escape_html(text.slice(at));
  };

  var collator = new Intl.Collator(undefined, { sensitivity: 'base', numeric: true });
  var NO_NAME  = '<em>no name</em>';

  function LevelPicker(options) {
    this.options = options;
    this.records = options.records || {};
    this.bests   = options.bests   || {};
    this.levels  = options.levels.map(function(l) {
      var name = l[1] || '';
      return { number: l[0], file: 'l' + l[0] + '.lvl', name: name, folded: fold(name), number_text: String(l[0]) };
    });
    this.by_file  = {};
    this.levels.forEach(function(level) { this.by_file[level.file] = level; }, this);
    this.sort_key = 'number';
    this.sort_dir = 1;
    this.query    = null;
    this.terms    = [];
    this.visible  = [];  // levels shown, in their order
    this.selected = null;
    this.current  = null;
  }

  LevelPicker.prototype.level = function(file) {
    return this.by_file[file];
  };

  // The level being played (marked in the list)
  LevelPicker.prototype.set_current = function(file) {
    if (this.current && this.current.row) this.current.row.classList.remove('lp-current');
    this.current = this.by_file[file] || null;
    if (this.current && this.current.row) this.current.row.classList.add('lp-current');
  };

  LevelPicker.prototype.build = function() {
    var self = this;
    var el = this.el = document.createElement('div');
    el.className = 'lp-overlay';
    el.innerHTML =
      '<div class="lp-dialog" role="dialog" aria-modal="true" aria-label="Levels">' +
        '<div class="lp-header">' +
          '<label class="lp-search">' + ICONS.search +
            '<input class="lp-filter" type="text" placeholder="Filter by name or number" autocomplete="off" spellcheck="false"' +
                  ' role="combobox" aria-expanded="true" aria-autocomplete="list" aria-controls="lp-list" aria-label="Filter the levels">' +
            '<button class="lp-clear" type="button" title="Clear the filter" aria-label="Clear the filter" hidden>' + ICONS.close + '</button>' +
            '<button class="lp-heart lp-favorites-only" type="button" title="Only your favorite levels" aria-label="Only your favorite levels" aria-pressed="false">' + ICONS.heart + '</button>' +
          '</label>' +
          '<span class="lp-count" aria-live="polite"></span>' +
          '<button class="lp-close" type="button" title="Close (Esc)" aria-label="Close">' + ICONS.close + '</button>' +
        '</div>' +
        '<div class="lp-columns">' +
          '<button class="lp-col lp-col-number" type="button" data-sort="number" title="Sort by number">#<span class="lp-sort">' + ICONS.sort + '</span></button>' +
          '<button class="lp-col lp-col-name" type="button" data-sort="name" title="Sort by name">Level<span class="lp-sort">' + ICONS.sort + '</span></button>' +
          '<button class="lp-col lp-col-best" type="button" data-sort="best" title="Sort by your best time">Your best<span class="lp-sort">' + ICONS.sort + '</span></button>' +
          '<button class="lp-col lp-col-record" type="button" data-sort="time" title="Sort by world record">World record<span class="lp-sort">' + ICONS.sort + '</span></button>' +
        '</div>' +
        '<div class="lp-list" id="lp-list" role="listbox" aria-label="Levels"></div>' +
        '<div class="lp-empty"></div>' +
        '<div class="lp-footer">' +
          '<button class="lp-button lp-open-button" type="button" title="Play the selected level (Enter or double-click)">Open</button>' +
        '</div>' +
      '</div>';

    this.dialog = el.querySelector('.lp-dialog');
    this.input  = el.querySelector('.lp-filter');
    this.list   = el.querySelector('.lp-list');
    this.footer = el.querySelector('.lp-footer');
    this.count  = el.querySelector('.lp-count');
    this.empty  = el.querySelector('.lp-empty');

    // the rows, built once
    var html = '';
    this.levels.forEach(function(level, i) {
      var record = self.records[level.file];
      html +=
        '<div class="lp-row" id="lp-row-' + level.number + '" role="option" aria-selected="false" data-index="' + i + '">' +
          '<span class="lp-first">' +
            '<button class="lp-heart" type="button" tabindex="-1" title="Add to your favorite levels" aria-label="Favorite" aria-pressed="false">' + ICONS.heart + '</button>' +
            '<span class="lp-number">' + level.number + '</span>' +
          '</span>' +
          '<span class="lp-name"><span class="lp-name-text">' + (level.name ? escape_html(level.name) : NO_NAME) + '</span></span>' +
          '<span class="lp-best"></span>' +
          '<span class="lp-record">' +
            (record
              ? '<button class="lp-watch" type="button" tabindex="-1" title="' + escape_html('Watch the world record (' + record.player + ')') + '" aria-label="Watch the world record">' + ICONS.watch + '</button>' +
                '<span class="lp-time" title="' + escape_html('World record by ' + record.player) + '">' + escape_html(self.options.format_time(record.time)) + '</span>'
              : '<span class="lp-time lp-none">&mdash;</span>') +
          '</span>' +
        '</div>';
    });
    this.list.innerHTML = html;
    var rows = this.list.children;
    this.levels.forEach(function(level, i) {
      level.row       = rows[i];
      level.heart_el  = rows[i].children[0].firstChild;
      level.number_el = rows[i].children[0].lastChild;
      self.show_favorite(level);
      level.name_el   = rows[i].children[1].firstChild;
      level.best_el   = rows[i].children[2];
      self.show_best(level);
    });
    if (this.current) this.current.row.classList.add('lp-current');

    // The keys stay in the list while it's open, wherever the focus is (the
    // game listens to the keys of the page: arrows, Enter, C uploads a capture...)
    this.trap = function(event) {
      if (!self.is_open) return;
      event.stopPropagation();
      if (event.type === 'keydown') self.keydown(event);
    };
    // (a double-click just after a choice: not on the game, under the list,
    // where it toggles the fullscreen)
    window.addEventListener('resize', function() {
      if (self.is_open) { if (!self.options.mobile) self.place(); self.align_columns(); }
    });
    window.addEventListener('dblclick', function(event) {
      if (Date.now() < (self.ignore_dblclick_until || 0)) { event.stopPropagation(); event.preventDefault(); }
    }, true);

    el.addEventListener('mousedown', function(event) { if (event.target === el) self.close(); });
    el.addEventListener('dblclick', function(event) { event.stopPropagation(); });
    // (filtering the thousands of rows is heavy: after a short pause in the typing)
    this.input.addEventListener('input', function() {
      clearTimeout(self.filter_timer);
      self.filter_timer = setTimeout(function() { self.filter_now(); }, FILTER_DELAY);
    });
    el.querySelector('.lp-close').addEventListener('click', function() { self.close(); });
    el.querySelector('.lp-open-button').addEventListener('click', function() { self.choose(self.selected, 'play'); });
    el.querySelectorAll('.lp-col').forEach(function(button) {
      button.addEventListener('click', function() {
        self.sort(button.getAttribute('data-sort'));
        self.focus_filter();
      });
    });

    this.list.addEventListener('click', function(event) {
      var row = event.target.closest('.lp-row');
      if (!row) return;
      var level = self.levels[row.getAttribute('data-index')];
      if (event.target.closest('.lp-heart')) {
        LevelFavorites.toggle(level.file, level.heart_el);
      } else if (event.target.closest('.lp-watch-best')) {
        self.choose(level, 'watch-best');
      } else if (event.target.closest('.lp-watch')) {
        self.choose(level, 'watch');
      } else if (self.options.mobile) {
        self.choose(level, 'play'); // (a phone: a tap opens the level)
      } else {
        self.select(level, false);
        self.focus_filter();
      }
    });
    this.list.addEventListener('dblclick', function(event) {
      var row = event.target.closest('.lp-row');
      if (!row || event.target.closest('.lp-watch, .lp-heart')) return;
      self.choose(self.levels[row.getAttribute('data-index')], 'play');
    });

    // the × of the filter: no text, all the levels (the keyboard of a phone
    // stays if it was open: the input keeps the focus)
    this.clear_button = el.querySelector('.lp-clear');
    this.clear_button.addEventListener('pointerdown', function(event) { event.preventDefault(); });
    this.clear_button.addEventListener('click', function(event) {
      event.preventDefault(); // (in the label: not a click on the input)
      self.input.value = '';
      self.filter();
      self.focus_filter();
    });

    // only the favorites
    this.favorites_button = el.querySelector('.lp-favorites-only');
    this.favorites_button.addEventListener('click', function(event) {
      event.preventDefault(); // (in the label: not a click on the input)
      self.favorites_only = !self.favorites_only;
      heart_animation(self.favorites_button, self.favorites_only); // (without sound)
      self.favorites_button.classList.toggle('lp-favorite', self.favorites_only);
      self.favorites_button.setAttribute('aria-pressed', String(self.favorites_only));
      self.query = null; // (filtered again)
      self.filter();
      self.focus_filter();
    });
    // a favorite added or removed (here or under the game)
    window.addEventListener('xmoto-favorites', function(event) {
      var level = self.by_file[event.detail.file];
      if (level && level.heart_el) self.show_favorite(level);
    });

    if (this.options.mobile) el.classList.add('lp-mobile');
    (this.options.container ? this.options.container() : document.body).appendChild(el);
    this.sort(null);
  };

  LevelPicker.prototype.show_favorite = function(level) {
    var favorite = LevelFavorites.has(level.file);
    level.heart_el.classList.toggle('lp-favorite', favorite);
    level.heart_el.setAttribute('aria-pressed', String(favorite));
    level.heart_el.title = favorite ? 'Remove from your favorite levels' : 'Add to your favorite levels';
  };

  LevelPicker.prototype.open = function() {
    if (!this.el) this.build();
    if (this.is_open) return;
    this.is_open = true;
    ['keydown', 'keyup', 'keypress'].forEach(function(type) { document.addEventListener(type, this.trap, true); }, this);
    this.el.classList.add('lp-open');
    document.documentElement.classList.add('lp-no-scroll');
    if (this.options.opened) this.options.opened();
    if (!this.options.mobile) this.place();
    this.align_columns();
    this.filter();
    this.select(this.current && !this.current.row.hidden ? this.current : this.visible[0], 'center');
    if (!this.options.mobile) { this.input.focus(); this.input.select(); }
  };

  // (a phone: the keyboard only shows when the filter is tapped)
  LevelPicker.prototype.focus_filter = function() {
    if (!this.options.mobile) this.input.focus({ preventScroll: true });
  };

  // The list over the game (options.align_with): narrower than it by the
  // margin on the left and on the right, taller by the margin above and
  // below. Otherwise (no room in the window), in the middle of the window
  var PLACE_MARGIN = 60, PLACE_MIN_HEIGHT = 360;

  LevelPicker.prototype.place = function() {
    var el = this.el, style = this.dialog.style;
    el.classList.remove('lp-aligned');
    style.marginTop = style.marginLeft = style.height = style.width = '';
    var target = this.options.align_with && this.options.align_with();
    if (!target) return;
    var rect = target.getBoundingClientRect();
    var top = rect.top - PLACE_MARGIN, left = rect.left + PLACE_MARGIN;
    var width = rect.width - 2 * PLACE_MARGIN, height = rect.height + 2 * PLACE_MARGIN;
    if (top < 8 || top + height > window.innerHeight - 8 || left < 8 || left + width > window.innerWidth - 8 ||
        height < PLACE_MIN_HEIGHT || width < 600) return;
    el.classList.add('lp-aligned');
    style.marginTop  = Math.round(top) + 'px';
    style.marginLeft = Math.round(left) + 'px';
    style.width      = width + 'px';
    style.height     = height + 'px';
  };

  // The titles above the values: the scrollbar of the list takes its width
  // from the rows, not from the titles
  LevelPicker.prototype.align_columns = function() {
    var columns = this.el.querySelector('.lp-columns');
    columns.style.paddingRight = '';
    var scrollbar = this.list.offsetWidth - this.list.clientWidth;
    if (scrollbar > 0) columns.style.paddingRight = (parseFloat(getComputedStyle(columns).paddingRight) + scrollbar) + 'px';
  };

  LevelPicker.prototype.close = function() {
    if (!this.is_open) return;
    this.is_open = false;
    ['keydown', 'keyup', 'keypress'].forEach(function(type) { document.removeEventListener(type, this.trap, true); }, this);
    this.el.classList.remove('lp-open');
    document.documentElement.classList.remove('lp-no-scroll');
    // (no focus left on a button: Space flips the bike, it would press it)
    if (document.activeElement && document.activeElement.blur) document.activeElement.blur();
    if (this.options.closed) this.options.closed();
  };

  // Shows the levels that match all the words of the filter (in the name, or
  // the beginning of the number), with the matches highlighted. The first one
  // is selected (without filter: the current level)
  LevelPicker.prototype.filter = function() {
    var query = this.input.value;
    if (query === this.query) return;
    this.query = query;
    this.clear_button.hidden = !query;

    var self = this;
    var terms = this.terms = query.trim().split(/\s+/).map(function(t) { return fold(t.replace(/^#/, '')).folded; }).filter(Boolean);
    var count = 0;
    this.levels.forEach(function(level) {
      var ranges = [], number_match = 0; // (length of the beginning of the number that matches)
      var match = terms.every(function(term) {
        var found = false;
        if (/^\d+$/.test(term) && level.number_text.indexOf(term) === 0) { found = true; number_match = Math.max(number_match, term.length); }
        var f = level.folded, at = f.folded.indexOf(term);
        while (at !== -1) {
          ranges.push([f.map[at], f.map[at + term.length - 1] + 1]);
          found = true;
          at = f.folded.indexOf(term, at + term.length);
        }
        return found;
      });
      if (match && self.favorites_only) match = LevelFavorites.has(level.file);
      level.row.hidden = !match;
      if (!match) return;
      count++;
      var name_html = level.name ? highlight(level.name, ranges) : NO_NAME;
      if (name_html !== level.name_html) { level.name_el.innerHTML = name_html; level.name_html = name_html; }
      var number_html = number_match ? '<mark>' + level.number_text.slice(0, number_match) + '</mark>' + level.number_text.slice(number_match) : level.number_text;
      if (number_html !== level.number_html) { level.number_el.innerHTML = number_html; level.number_html = number_html; }
    });

    var filtered = terms.length || this.favorites_only;
    this.count.textContent = this.favorites_only ? count + (count === 1 ? ' favorite' : ' favorites')
                           : terms.length ? count + ' of ' + this.levels.length + ' levels' : this.levels.length + ' levels';
    this.empty.textContent = this.favorites_only && !LevelFavorites.count() ? 'No favorite level yet'
                                                                           : 'No level matches this filter';
    this.empty.classList.toggle('lp-shown', count === 0);
    this.list.hidden = count === 0;
    this.update_visible();
    if (filtered) this.select(this.visible[0], 'start');
    else this.select(this.current && !this.current.row.hidden ? this.current : this.visible[0], 'center');
  };

  // The best time of the player on a level (a new one: LocalRecords)
  LevelPicker.prototype.set_best = function(file, time) {
    this.bests[file] = { time: time };
    var level = this.by_file[file];
    if (level && level.best_el) this.show_best(level);
  };

  LevelPicker.prototype.show_best = function(level) {
    var best = this.bests[level.file];
    level.best_el.innerHTML = best
      ? '<button class="lp-watch lp-watch-best" type="button" tabindex="-1" title="Watch your best run" aria-label="Watch your best run">' + ICONS.watch + '</button>' +
        '<span class="lp-best-time">' + escape_html(this.options.format_time(best.time)) + '</span>'
      : '&mdash;';
    level.best_el.classList.toggle('lp-none', !best);
    // (better than the world record)
    var record = this.records[level.file];
    level.best_el.classList.toggle('lp-beaten', !!(best && record && best.time <= record.time));
  };

  // Sorts by number, name, best time or record time (again: the other way)
  LevelPicker.prototype.sort = function(key) {
    if (key) {
      if (key === this.sort_key) this.sort_dir = -this.sort_dir;
      else { this.sort_key = key; this.sort_dir = 1; }
    }
    var dir = this.sort_dir, records = this.records, bests = this.bests, by = this.sort_key;
    var sorted = this.levels.slice().sort(function(a, b) {
      var c;
      if (by === 'name') {
        if (!a.name !== !b.name) return a.name ? -1 : 1; // (no name: at the end)
        c = collator.compare(a.name, b.name);
      } else if (by === 'time' || by === 'best') {
        var list = by === 'time' ? records : bests;
        var ra = list[a.file], rb = list[b.file];
        if (!ra !== !rb) return ra ? -1 : 1; // (no time: at the end)
        c = ra ? ra.time - rb.time : 0;
      } else {
        c = 0;
      }
      return (c || a.number - b.number) * (by === 'number' || c ? dir : 1);
    });
    var fragment = document.createDocumentFragment();
    sorted.forEach(function(level) { fragment.appendChild(level.row); });
    this.list.appendChild(fragment);

    this.el.querySelectorAll('.lp-col').forEach(function(button) {
      var active = button.getAttribute('data-sort') === by;
      button.classList.toggle('lp-sorted', active);
      button.classList.toggle('lp-desc', active && dir < 0);
    });
    this.update_visible();
    if (this.selected) this.scroll_to(this.selected, 'center');
  };

  LevelPicker.prototype.update_visible = function() {
    var visible = [];
    var rows = this.list.children;
    for (var i = 0; i < rows.length; i++) if (!rows[i].hidden) visible.push(this.levels[rows[i].getAttribute('data-index')]);
    this.visible = visible;
  };

  LevelPicker.prototype.select = function(level, scroll) {
    if (this.selected && this.selected.row) {
      this.selected.row.classList.remove('lp-selected');
      this.selected.row.setAttribute('aria-selected', 'false');
    }
    this.selected = level || null;
    this.el.querySelector('.lp-open-button').disabled = !level;
    if (!level) {
      this.input.removeAttribute('aria-activedescendant');
      return;
    }
    level.row.classList.add('lp-selected');
    level.row.setAttribute('aria-selected', 'true');
    this.input.setAttribute('aria-activedescendant', level.row.id);
    if (scroll !== false) this.scroll_to(level, scroll);
  };

  // (the rows are positioned in the list: .lp-list is position: relative)
  LevelPicker.prototype.scroll_to = function(level, where) {
    // (the bottom of the list is under the see-through footer)
    var list = this.list, row = level.row, height = list.clientHeight - this.footer.offsetHeight;
    var top = row.offsetTop, bottom = top + row.offsetHeight;
    if (where === 'center') list.scrollTop = top - (height - row.offsetHeight) / 2;
    else if (where === 'start') list.scrollTop = top;
    else if (top < list.scrollTop) list.scrollTop = top;
    else if (bottom > list.scrollTop + height) list.scrollTop = bottom - height;
  };

  LevelPicker.prototype.move = function(delta) {
    if (!this.visible.length) return;
    var i = this.visible.indexOf(this.selected);
    i = i === -1 ? 0 : Math.max(0, Math.min(this.visible.length - 1, i + delta));
    this.select(this.visible[i], 'nearest');
  };

  // The level before or after a level (delta: -1 or 1) in the order of the
  // list (even closed), only the favorites if it shows them (not the text of
  // its filter). null: none (the end of the list). No favorite: all the levels
  LevelPicker.prototype.neighbour = function(file, delta) {
    var self = this;
    var order = this.el ? Array.prototype.map.call(this.list.children, function(row) { return self.levels[row.getAttribute('data-index')]; })
                        : this.levels;
    var favorites = !!this.favorites_only && LevelFavorites.count() > 0;
    var shown = function(level) { return !favorites || LevelFavorites.has(level.file); };
    var i = order.indexOf(this.by_file[file]);
    if (i === -1) i = delta > 0 ? -1 : order.length;
    for (i += delta; i >= 0 && i < order.length; i += delta) if (shown(order[i])) return order[i];
    return null;
  };

  // What the arrows follow, when it isn't all the levels by number (their
  // title): 'your favorite levels, sorted by name'
  LevelPicker.prototype.describe = function() {
    if (!this.el) return null;
    var favorites = !!this.favorites_only && LevelFavorites.count() > 0;
    var sorts = { name: 'name', best: 'your best time', time: 'world record' };
    var sorted = this.sort_key !== 'number' || this.sort_dir < 0
      ? 'sorted by ' + (sorts[this.sort_key] || 'number') + (this.sort_dir < 0 ? ', the other way' : '') : null;
    if (favorites) return 'your favorite levels' + (sorted ? ', ' + sorted : '');
    return sorted && 'the levels ' + sorted;
  };

  // The filter waiting for the end of the typing, at once (a key of the list
  // or a choice: on the levels that match what's typed)
  LevelPicker.prototype.filter_now = function() {
    clearTimeout(this.filter_timer);
    this.filter_timer = null;
    this.filter();
  };

  LevelPicker.prototype.keydown = function(event) {
    // (the keys of the list act on the levels that match what's typed)
    if (this.filter_timer && /^(Enter|ArrowDown|ArrowUp|PageDown|PageUp)$/.test(event.key)) this.filter_now();
    // the keys of the list, unless a button has the focus (Enter: its own action)
    var on_button = !!(event.target.closest && event.target.closest('button'));
    var page = Math.max(1, Math.floor((this.list.clientHeight - this.footer.offsetHeight) / ROW_HEIGHT) - 1);
    switch (event.key) {
      case 'Escape': // (first the filter, then the list)
        if (this.input.value) { this.input.value = ''; this.filter(); this.input.focus(); }
        else this.close();
        break;
      case 'Tab': // (the focus stays in the dialog)
        var focusable = Array.prototype.filter.call(this.dialog.querySelectorAll('input, button:not([tabindex="-1"])'), function(b) { return !b.disabled; });
        var i = focusable.indexOf(document.activeElement);
        focusable[(i + (event.shiftKey ? -1 : 1) + focusable.length) % focusable.length].focus();
        break;
      case 'ArrowDown': if (on_button) return; this.move(1); break;
      case 'ArrowUp':   if (on_button) return; this.move(-1); break;
      case 'PageDown':  if (on_button) return; this.move(page); break;
      case 'PageUp':    if (on_button) return; this.move(-page); break;
      case 'Enter':     if (on_button) return; this.choose(this.selected, event.shiftKey ? 'watch' : 'play'); break;
      default: return;
    }
    event.preventDefault();
  };

  // Plays the level ('play'), or watches its world record ('watch': played if it has none)
  LevelPicker.prototype.choose = function(level, mode) {
    if (this.filter_timer) { this.filter_now(); if (level !== this.selected && !this.visible.includes(level)) level = this.selected; }
    if (!level) return;
    if (mode === 'watch' && !this.records[level.file]) mode = 'play';
    if (mode === 'watch-best' && !this.bests[level.file]) return;
    this.ignore_dblclick_until = Date.now() + 500;
    this.close();
    this.options.choose(level.file, mode);
  };

  LevelPicker.switch_sound   = switch_sound;
  LevelPicker.no_level_sound = no_level_sound;
  window.LevelPicker = LevelPicker;
})();
