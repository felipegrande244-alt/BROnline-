export const config = { rateLimit: { windowLimit: 5, windowSize: 60, aggregateBy: ['ip'] } };
const reply=(body,status)=>Response.json(body,{status,headers:{'Cache-Control':'no-store'}});
export default async function(request){
 if(request.method!=='POST')return reply({error:'Método não permitido'},405);
 try{
  const raw=await request.text();if(raw.length>2048)return reply({error:'Dados inválidos'},400);
  const {username,password}=JSON.parse(raw);
  if(typeof username!=='string'||!/^[a-z0-9_]{3,24}$/.test(username)||typeof password!=='string'||password.length<6||new TextEncoder().encode(password).length>72)return reply({error:'Usuário ou senha inválidos (senha de 6 a 72 bytes).'},400);
  const url=process.env.SUPABASE_URL,key=process.env.SUPABASE_SERVICE_ROLE_KEY;
  if(!url||!key)return reply({error:'Configuração do servidor ausente.'},503);
  const r=await fetch(url.replace(/\/$/,'')+'/auth/v1/admin/users',{method:'POST',headers:{apikey:key,Authorization:'Bearer '+key,'Content-Type':'application/json'},body:JSON.stringify({email:username+'@bronline.netlify.app',password,email_confirm:true})});
  if(!r.ok)return reply({error:r.status===429?'Muitas tentativas. Aguarde.':'Não foi possível criar a conta. Verifique o usuário ou tente outro.'},r.status===429?429:400);
  return reply({ok:true},201);
 }catch{return reply({error:'Cadastro indisponível. Tente novamente.'},503);}
}
