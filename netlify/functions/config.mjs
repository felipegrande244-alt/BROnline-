export default async ()=>{const url=process.env.SUPABASE_URL||'',key=process.env.SUPABASE_ANON_KEY||'';return Response.json({url,key},{status:url&&key?200:503,headers:{'Cache-Control':'no-store'}})};
