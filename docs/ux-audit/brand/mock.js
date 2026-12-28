// Small phone mock-ups of the list and the entry, colored by a palette from brand.js.
const mockCss = `
.ph{--w:300px;width:var(--w);max-width:100%;border-radius:30px;overflow:hidden;background:var(--bg);color:var(--text);font:400 14px/1.35 Inter,system-ui,sans-serif;border:1px solid var(--line);text-align:left;display:flex;flex-direction:column;height:590px}
.ph *{box-sizing:border-box}
.ph .top{display:flex;align-items:center;gap:10px;padding:18px 18px 10px}
.ph .top b{font-size:21px;font-weight:700;flex:1}
.ph .sr{margin:0 16px 10px;background:var(--tint);color:var(--soft);border-radius:10px;padding:11px 14px}
.ph .rw{display:flex;align-items:center;gap:12px;padding:9px 16px}
.ph .rw>span:nth-child(2){flex:1;min-width:0}
.ph .rw b{display:block;font-weight:600;font-size:15px}
.ph .rw small,.ph .fl small{font-size:13px;color:var(--soft);display:block}
.ph .lt{width:36px;height:36px;border-radius:9px;display:grid;place-items:center;font-weight:700;font-size:16px;flex:none}
.ph .cp{width:17px;height:17px;flex:none;color:var(--soft)}
.ph .nav{margin-top:auto;display:flex;background:var(--tint);padding:9px 6px 14px;font-size:13px;color:var(--soft);text-align:center}
.ph .nav span{flex:1;display:grid;justify-items:center;gap:3px}
.ph .nav i{width:44px;height:25px;border-radius:13px;display:grid;place-items:center}
.ph .nav .on{color:var(--text);font-weight:600}.ph .nav .on i{background:var(--primary);color:var(--onp)}
.ph .new{align-self:flex-end;margin:-54px 14px 12px 0;background:var(--primary);color:var(--onp);font-weight:600;border-radius:14px;padding:13px 18px;position:relative}
.ph .hd{display:flex;gap:12px;align-items:center;padding:8px 18px 14px}
.ph .hd .lt{width:46px;height:46px;font-size:21px}.ph .hd b{font-size:20px;display:block}
.ky{margin:0 16px 8px;display:grid;font-size:13px}
.ky div{display:flex;align-items:center;gap:10px;min-height:62px;padding:8px 14px 8px 20px}
.ky div>span{flex:1}.ky strong{display:block;font:700 16px/1.3 "JetBrains Mono",ui-monospace,monospace}
.ky .a{background:var(--k1);color:var(--o1);clip-path:polygon(16px 0,calc(100% - 82px) 0,calc(100% - 58px) 80%,calc(100% - 40px) 100%,0 100%,12px 8px);padding-right:92px}
.ky .b{background:var(--k2);color:var(--o2);border-radius:0 9px 9px 0}
.ky .c{background:var(--k3);color:var(--o3);clip-path:polygon(0 0,calc(100% - 40px) 0,calc(100% - 58px) 20%,calc(100% - 82px) 100%,16px 100%,12px calc(100% - 8px));padding-right:92px;grid-area:3/1}
.ky .t{grid-area:3/1;justify-self:end;margin-right:12px;width:26px;height:30px;min-height:0;padding:0;background:var(--k3);border-radius:0 0 5px 5px}
.ky .btn{background:var(--o2);color:var(--k2);border-radius:7px;padding:10px 12px;font-weight:700;font-size:14px}
.ky.gap{row-gap:5px}.ky.gap .b{border-radius:9px}.ky.gap .t{background:var(--k2);margin-top:-5px}
.ph .fl{display:flex;align-items:center;margin:0 18px;padding:10px 0;border-top:1px solid var(--line)}
.ph .fl span{flex:1}.ph .fl a{color:var(--primary);font-weight:500}
.ph .bt{margin:auto 18px 20px;background:var(--primary);color:var(--onp);text-align:center;font-weight:600;border-radius:12px;padding:13px}
`;

const copyIcon = '<svg class="cp" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round" aria-hidden="true"><rect x="8.500" y="8.500" width="12" height="12" rx="2"/><path d="M15.500 8.500v-5h-12v12h5"/></svg>';
const themeVars = t => `--bg:${t.bg};--tint:${t.tint};--text:${t.text};--soft:${t.soft};--line:${t.line};--primary:${t.primary};--onp:${t.onp};`
  + t.k.map((c, i) => `--k${i + 1}:${c};--o${i + 1}:${t.on[i]}`).join(';');
const letter = (l, h, dark) => `<span class="lt" style="background:hsl(${h} ${dark ? 30 : 62}% ${dark ? 24 : 90}%);color:hsl(${h} ${dark ? 70 : 60}% ${dark ? 84 : 26}%)">${l}</span>`;

const mockList = (pal, mode, logo) => {
  const t = PALETTES[pal][mode], d = mode === 'dark';
  const rows = [['Example Bank', '40028117', 205], ['Fastmail', 'alex.demo@example.com', 330], ['GitHub', 'alexdemo', 20], ['Gmail', 'alex.demo@gmail.example', 140], ['Jira', 'alex@company.example', 250], ['Netflix', 'alex.demo@example.com', 0]];
  const dot = '<svg width="15" height="15" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true">';
  return `<div class="ph" style="${themeVars(t)}"><div class="top">${logoSvg(logo, t.k, 34)}<b>Personal</b></div><div class="sr">Search</div>`
    + rows.map(([n, u, h]) => `<div class="rw">${letter(n[0], h, d)}<span><b>${n}</b><small>${u}</small></span>${copyIcon}</div>`).join('')
    + `<div style="flex:1"></div><div class="new">New</div><div class="nav" style="margin-top:0"><span class="on"><i>${dot}<circle cx="5" cy="11" r="3"/><path d="M7.500 8.500L14 2"/></svg></i>Entries</span><span><i>${dot}<circle cx="8" cy="9" r="5"/><path d="M8 9V6M6 1h4"/></svg></i>Codes</span><span><i>${dot}<path d="M2 5h12M2 11h12"/></svg></i>Settings</span></div></div>`;
};

const mockEntry = (pal, mode, logo) => {
  const t = PALETTES[pal][mode], d = mode === 'dark';
  return `<div class="ph" style="${themeVars(t)}"><div class="top"><b style="font-size:16px;font-weight:500;color:var(--soft)">Back</b><span style="color:var(--primary);font-weight:600">Edit</span></div>
<div class="hd">${letter('G', 20, d)}<span><b>GitHub</b><small style="color:var(--soft)">Work</small></span></div>
<div class="ky ${logo === 'bars' ? 'gap' : ''}"><div class="a"><span>Username<strong>alexdemo</strong></span>${copyIcon.replace('class="cp"', 'width="18" height="18"')}</div><div class="b"><span>Password<strong>••••••••••</strong></span><span class="btn" style="flex:none">Copy</span></div><div class="c"><span>Code, 18 s<strong style="font-size:20px">490 282</strong></span>${copyIcon.replace('class="cp"', 'width="18" height="18"')}</div><i class="t"></i></div>
<div class="fl" style="border:0"><span><small>Website</small><a>github.com</a></span>${copyIcon}</div>
<div class="fl"><span><small>Notes</small>Recovery codes are in the safe.</span></div>
<div class="bt">Open website</div></div>`;
};
