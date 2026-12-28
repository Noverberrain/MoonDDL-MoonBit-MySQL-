///|
fn report_css() -> String {
  (
    #|*{box-sizing:border-box}
    #|body{margin:0;background:#f3f6f8;color:#172942;font:15px/1.65 "Segoe UI","Microsoft YaHei",sans-serif;overflow-wrap:anywhere}
    #|.wrap{width:min(1040px,92%);margin:auto}
    #|header{background:#10273b;color:white;padding:24px 0 62px;overflow:hidden}
    #|.brand,.intro,.filters,.tools,.line,button{display:flex;align-items:center;gap:12px}
    #|.brand{font:bold 22px "Segoe UI",sans-serif;letter-spacing:-.6px}
    #|.brand span{font:12px Consolas,monospace;letter-spacing:1px;color:#b8cbda;border-left:1px solid #526378;padding-left:16px}
    #|button,input{font:inherit;color:inherit;background:none;border:0;border-radius:6px}
    #|button{cursor:pointer;justify-content:center}
    #|button:hover{background:#e5eff2}
    #|button:focus-visible,summary:focus-visible,input:focus-visible{outline:3px solid #289db5;outline-offset:2px}
    #|#print,.copy{margin-left:auto;border:1px solid #547082;color:white;font:14px "Microsoft YaHei",sans-serif;padding:8px 14px}
    #|#print:hover,.copy:hover{background:#345467}
    #|.intro,.tools{justify-content:space-between}
    #|.intro{margin-top:32px;position:relative;isolation:isolate}
    #|.intro:before{content:"";position:absolute;inset:-160px -5% -160px 42%;background:repeating-radial-gradient(ellipse at 65% 90%,transparent 0 18px,#8ae7d41a 19px,transparent 20px);z-index:-1;transform:rotate(-18deg);mask-image:linear-gradient(90deg,transparent,#000)}
    #|h1,h2,h3,p{margin:0}
    #|h1{font-size:32px;letter-spacing:1px;margin-bottom:12px}
    #|.files{display:grid;grid-template-columns:auto 1fr;gap:3px 16px;color:#adc2d2;font-size:13px}
    #|code,pre{font:14px/1.65 Consolas,"Courier New",monospace}
    #|.files code{color:#edf6fc}
    #|.total{text-align:right;flex:none;color:#c6d8e3;font-size:14px}
    #|strong{font:600 58px/1.2 "Segoe UI",sans-serif;color:#90f4d9}
    #|.panel,article,.empty{background:white;border:1px solid #dce4e9;border-radius:12px;padding:22px 26px}
    #|.panel{margin-top:-33px;position:relative;box-shadow:0 6px 18px #112c4110}
    #|.bar{display:flex;height:9px;gap:3px;border-radius:5px;overflow:hidden;background:#eef2f4}
    #|.high{--ink:#ac3027;--tint:#fff0ec;--dot:#e55c4d}
    #|.medium{--ink:#8a5307;--tint:#fff4d9;--dot:#eca739}
    #|.low{--ink:#076b56;--tint:#e0f7ee;--dot:#24aa86}
    #|.unknown{--ink:#4d6074;--tint:#eef1f6;--dot:#8395ae}
    #|i{background:var(--dot)}
    #|.filters{margin-top:16px;gap:8px}
    #|.filters button{flex:1;padding:8px 0;font-size:14px;gap:8px;min-width:0}
    #|.filters i{width:9px;height:9px;border-radius:50%}
    #|b{font:600 20px "Segoe UI",sans-serif}
    #|[aria-pressed=true],[aria-pressed=true]:hover{background:#17364a;color:white}
    #|.tools{margin:32px 0 6px}
    #|h2{font-size:21px}
    #|small,.note,.source,footer{color:#536b80;font-size:13px;font-weight:400}
    #|small{margin-left:6px}
    #|input{background:white;border:1px solid #ccd8df;padding:7px 14px;width:255px;font-size:14px}
    #|.note{margin-bottom:18px}
    #|article{margin-bottom:14px;border-left:4px solid var(--dot)}
    #|.line{flex-wrap:wrap;gap:8px 12px}
    #|.badge{background:var(--tint);color:var(--ink);border-radius:5px;padding:3px 10px;font-size:13px;font-weight:600}
    #|h3{font-size:17px}
    #|.rule{font-weight:bold;color:#536b80}
    #|.source{margin-left:auto}
    #|article p{margin-top:12px;color:#364d62}
    #|details{margin-top:14px;border-top:1px solid #e6ecf0;padding-top:12px}
    #|summary,#reset{cursor:pointer;color:#006e67;font-weight:600;font-size:14px}
    #|.sql{background:#112a3c;color:#c3f4e6;border-radius:8px;padding:14px 18px;margin-top:10px}
    #|pre{margin:0;white-space:pre-wrap;overflow-wrap:anywhere;clear:both}
    #|.copy{font-size:12px;padding:5px 10px}
    #|.empty{text-align:center}
    #|#reset{display:inline-block}
    #|footer{text-align:center;padding:24px 0 36px}
    #|html:not(.js) .interactive{display:none}
    #|@media(max-width:700px){
    #|.brand span,.intro:before,.filters i{display:none}
    #|.intro,.tools{display:block;margin-top:20px}
    #|.total{display:flex;align-items:baseline;gap:5px;text-align:left;margin-top:12px}
    #|.total div{margin-left:auto;font-size:12px}
    #|strong{font-size:28px}
    #|h1{font-size:25px}
    #|.files code{font-size:12px}
    #|.filters{gap:2px}
    #|.filters button{font-size:12px;flex-direction:column-reverse;gap:2px}
    #|.panel,article{padding:15px 12px}
    #|input{width:100%;margin-top:10px}
    #|.source{width:100%;font-size:12px}
    #|h3{font-size:15px}
    #|}
    #|@media print{
    #|.interactive,.filters,#empty,#shown,.intro:before{display:none!important}
    #|header,body,.files,.files code,.total,strong,.sql{background:white;color:black}
    #|header{padding:0}
    #|.panel{margin:16px 0;box-shadow:none}
    #|article{break-inside:avoid}
    #|article[hidden]{display:block!important}
    #|.bar,.badge{print-color-adjust:exact}
    #|}
  )
}

///|
fn report_script() -> String {
  (
    #|const all = document.querySelectorAll('article');
    #|const buttons = document.querySelectorAll('[data-filter]');
    #|const search = document.querySelector('input');
    #|let selected = 'all';
    #|function update() {
    #|  const term = search.value.trim().toLowerCase();
    #|  let shown = 0;
    #|  for (const button of buttons) button.setAttribute('aria-pressed',button.dataset.filter === selected);
    #|  for (const row of all) {
    #|    row.hidden = (selected !== 'all' && selected !== row.dataset.risk) ||
    #|      !row.textContent.toLowerCase().includes(term);
    #|    if (!row.hidden) shown++;
    #|  }
    #|  document.querySelector('#shown').textContent = shown + ' 项';
    #|  if (all.length) document.querySelector('#empty').hidden = shown !== 0;
    #|}
    #|buttons.forEach(button => button.onclick = () => {
    #|  selected = button.dataset.filter;
    #|  update();
    #|});
    #|search.oninput = update;
    #|const reset = document.querySelector('#reset');
    #|if (reset) reset.onclick = () => {selected='all';search.value='';update();search.focus()};
    #|for (const button of document.querySelectorAll('.copy')) {
    #|  button.onclick = async () => {
    #|    const code = button.nextElementSibling;
    #|    try {
    #|      await navigator.clipboard.writeText(code.textContent);
    #|      button.textContent = '已复制';
    #|    } catch {
    #|      window.getSelection().selectAllChildren(code);
    #|      button.textContent = '已选中，请手动复制';
    #|    }
    #|    setTimeout(() => button.textContent = '复制 SQL',2400);
    #|  };
    #|}
    #|let closed = [];
    #|window.onbeforeprint = () => {
    #|  closed = [...document.querySelectorAll('details:not([open])')];
    #|  closed.forEach(d => d.open = true);
    #|};
    #|window.onafterprint = () => closed.forEach(d => d.open = false);
    #|document.querySelector('#print').onclick = () => window.print();
    #|document.documentElement.classList.add('js');
  )
}
