let installPrompt;
const banner=document.getElementById('pwaInstall');
window.addEventListener('beforeinstallprompt',e=>{e.preventDefault();installPrompt=e;if(!sessionStorage.getItem('pwaDismissed'))banner.hidden=false;});
document.getElementById('installApp').onclick=async()=>{if(!installPrompt)return;try{await installPrompt.prompt();await installPrompt.userChoice;}finally{installPrompt=null;banner.hidden=true;}};
document.getElementById('dismissInstall').onclick=()=>{banner.hidden=true;sessionStorage.setItem('pwaDismissed','1');};
window.addEventListener('appinstalled',()=>{banner.hidden=true;installPrompt=null;});
if('serviceWorker' in navigator)window.addEventListener('load',()=>navigator.serviceWorker.register('/sw.js').catch(console.warn));
