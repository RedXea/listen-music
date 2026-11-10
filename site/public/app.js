// Лендинг Listen Music: счётчик скачиваний, появление блоков и мелочи.

document.documentElement.classList.add('js');

const $ = (selector, root = document) => root.querySelector(selector);
const $$ = (selector, root = document) => [...root.querySelectorAll(selector)];

const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)').matches;
const animated = new WeakMap();
let lastTotal = null;

function formatNumber(value) {
  return new Intl.NumberFormat('ru-RU').format(value);
}

function formatBytes(bytes) {
  if (!bytes || bytes <= 0) return '—';
  const mb = bytes / (1024 * 1024);
  if (mb >= 1024) return `${(mb / 1024).toFixed(1).replace('.', ',')} ГБ`;
  if (mb >= 100) return `${Math.round(mb)} МБ`;
  return `${mb.toFixed(1).replace('.', ',')} МБ`;
}

function animateValue(element, from, to) {
  const start = performance.now();
  const duration = 900;
  const previous = animated.get(element);
  if (previous) cancelAnimationFrame(previous);

  const step = (now) => {
    const t = Math.min(1, (now - start) / duration);
    const eased = 1 - Math.pow(1 - t, 3);
    element.textContent = formatNumber(Math.round(from + (to - from) * eased));
    if (t < 1) {
      animated.set(element, requestAnimationFrame(step));
    } else {
      animated.delete(element);
    }
  };
  animated.set(element, requestAnimationFrame(step));

  // Если вкладка/Minimized-окно не отдают кадры, цифра всё равно должна
  // доехать до финального значения.
  clearTimeout(element._counterFallback);
  element._counterFallback = setTimeout(() => {
    if (element.dataset.value === String(to)) {
      element.textContent = formatNumber(to);
    }
  }, duration + 200);
}

function setCounter(key, value) {
  $$(`[data-count="${key}"]`).forEach((element) => {
    const current = Number(element.dataset.value || 0);
    if (current === value) return;
    element.dataset.value = String(value);
    if (reducedMotion || document.hidden) {
      element.textContent = formatNumber(value);
    } else {
      animateValue(element, current, value);
    }
  });
}

function setText(selector, value) {
  const element = $(selector);
  if (element) element.textContent = value;
}

function applyStats(stats) {
  const android = stats.android || 0;
  const windows = stats.windows || 0;
  const total = stats.total != null ? stats.total : android + windows;

  setCounter('android', android);
  setCounter('windows', windows);
  setCounter('total', total);

  if (lastTotal !== null && lastTotal !== total && !reducedMotion) {
    const live = $('.live');
    if (live) {
      live.classList.remove('flash');
      void live.offsetWidth;
      live.classList.add('flash');
    }
  }
  lastTotal = total;

  if (stats.androidBytes) {
    setText('[data-size="android"]', formatBytes(stats.androidBytes));
  }
  if (stats.windowsBytes) {
    setText('[data-size="windows"]', formatBytes(stats.windowsBytes));
  }
}

async function loadStats() {
  try {
    const response = await fetch('/api/stats', { cache: 'no-store' });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    applyStats(await response.json());
  } catch (error) {
    // Сервер может быть запущен до первой сборки — оставляем нули.
    console.warn('stats unavailable', error);
  }
}

let toastTimer;

function showToast(message) {
  const toast = $('#toast');
  if (!toast) return;
  toast.textContent = message;
  toast.classList.add('show');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => toast.classList.remove('show'), 4200);
}

function trackDownloads() {
  $$('a[href^="/download/"]').forEach((link) => {
    link.addEventListener('click', () => {
      const isAndroid = link.getAttribute('href').includes('android');
      showToast(
        isAndroid
          ? 'Загрузка APK началась — разрешите установку из этого источника.'
          : 'Загрузка архива началась — распакуйте и запустите .exe.',
      );
      // Счётчик увеличивается на сервере в момент запроса, поэтому
      // обновляем цифры чуть позже.
      setTimeout(loadStats, 1600);
      setTimeout(loadStats, 4500);
    });
  });
}

function revealOnScroll() {
  const elements = $$('.reveal');
  if (reducedMotion) {
    elements.forEach((element) => element.classList.add('in'));
    return;
  }

  const check = () => {
    const viewport = window.innerHeight || document.documentElement.clientHeight;
    for (const element of elements) {
      if (element.classList.contains('in')) continue;
      const rect = element.getBoundingClientRect();
      if (rect.top < viewport - 36 && rect.bottom > 0) {
        element.classList.add('in');
      }
    }
  };

  const request = () => check();

  window.addEventListener('scroll', request, { passive: true });
  window.addEventListener('resize', request);
  window.addEventListener('load', check);
  request();

  // Некоторые движки не присылают scroll при программной прокрутке или
  // восстановлении позиции — подстраховываемся коротким опросом.
  const timer = setInterval(() => {
    check();
    if (elements.every((element) => element.classList.contains('in'))) {
      clearInterval(timer);
    }
  }, 600);
}

function pointerGlow() {
  if (!matchMedia('(pointer: fine)').matches || reducedMotion) return;
  let frame = 0;
  let x = 0;
  let y = 0;
  window.addEventListener(
    'pointermove',
    (event) => {
      x = event.clientX;
      y = event.clientY;
      if (frame) return;
      frame = requestAnimationFrame(() => {
        frame = 0;
        document.documentElement.style.setProperty('--mx', `${x}px`);
        document.documentElement.style.setProperty('--my', `${y}px`);
      });
    },
    { passive: true },
  );
}

loadStats();
trackDownloads();
revealOnScroll();
pointerGlow();
setInterval(loadStats, 20000);
