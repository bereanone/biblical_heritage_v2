const inkCache = new Map();

// Highlight backgrounds are document colors, so their ink must not follow the
// page's night/sepia text color. Let the browser resolve named and CSS colors.
export function highlightInk(color) {
  const input = String(color ?? '').trim();
  if (!input || input.length > 80 ||
      !/^(?:#[0-9a-f]{3,8}|[a-z]+|(?:rgb|hsl)a?\([0-9\s.,%+\/-]+\))$/i.test(input)) return null;
  if (inkCache.has(input)) return inkCache.get(input);
  const probe = document.createElement('span');
  probe.style.color = input;
  if (!probe.style.color) return null;
  probe.style.position = 'absolute';
  probe.style.visibility = 'hidden';
  document.body.append(probe);
  const resolved = getComputedStyle(probe).color;
  probe.remove();
  const channels = /^rgba?\(\s*(\d+)[,\s]+(\d+)[,\s]+(\d+)(?:[,\s/]+([\d.]+))?\s*\)$/i.exec(resolved);
  if (!channels || (channels[4] != null && Number(channels[4]) < 1)) return null;
  const luminance = channels.slice(1, 4).map(Number).map(value => {
    const v = value / 255;
    return v <= .04045 ? v / 12.92 : ((v + .055) / 1.055) ** 2.4;
  }).reduce((sum, value, index) => sum + value * [.2126, .7152, .0722][index], 0);
  const darkInk = '#171717', darkLuminance = .00857;
  const ink = (luminance + .05) / (darkLuminance + .05) >=
    1.05 / (luminance + .05) ? darkInk : '#ffffff';
  inkCache.set(input, ink);
  return ink;
}
