// node film.cjs dir w h tall from to step : frames for one worker
const {chromium}=require('playwright'),http=require('http'),fs=require('fs');
(async()=>{const [,,dir,w,h,tall,from,to,step]=process.argv;const s=http.createServer((q,r)=>r.end(fs.readFileSync('.'+decodeURIComponent(q.url.split('?')[0])))).listen(0);await new Promise(r=>s.once('listening',r));fs.mkdirSync(dir,{recursive:true});
const b=await chromium.launch({args:['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader','--ignore-gpu-blocklist']});const p=await b.newPage({viewport:{width:640,height:360}});p.on('pageerror',e=>console.log('ERR',e.message.slice(0,600)));
await p.goto(`http://localhost:${s.address().port}/scene.html`);await p.evaluate(([w,h,t])=>{setup(w,h,t);window.k2=document.createElement('canvas');k2.width=w;k2.height=h;},[+w,+h,tall==='1']);await p.waitForTimeout(500);
for(let f=+from;f<+to;f+=+step){const file=`${dir}/${String(f).padStart(4,'0')}.jpg`;if(fs.existsSync(file))continue;const t=f/30;const n=t>2.9&&t<4.75?4:t<1.85?2:t>5.1&&t<5.8?2:1;
const d=await p.evaluate(([t,n])=>{const x=k2.getContext('2d');for(let i=0;i<n;i++){draw(t+i/n*.5/30);x.globalAlpha=1/(i+1);x.drawImage(document.getElementById('c'),0,0);}return k2.toDataURL('image/jpeg',.97)},[t,n]);fs.writeFileSync(file,Buffer.from(d.split(',')[1],'base64'));}
await b.close();s.close();})();
