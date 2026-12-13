const CACHE="dipali-scooty-shell-v17";
const CORE=["./","./index.html","./manifest.json","./icon.svg","./rider-icon-192.jpg","./rider-icon-512.svg"];
self.addEventListener("install",event=>{
 event.waitUntil(caches.open(CACHE).then(cache=>cache.addAll(CORE)));
 self.skipWaiting();
});
self.addEventListener("activate",event=>{
 event.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(key=>key!==CACHE).map(key=>caches.delete(key)))).then(()=>self.clients.claim()));
});
self.addEventListener("fetch",event=>{
 const req=event.request;
 if(req.method!=="GET")return;
 const url=new URL(req.url);
 if(url.origin!==self.location.origin)return;
 if(req.mode==="navigate"){
  event.respondWith((async()=>{
   const cached=await caches.match("./index.html");
   const network=fetch(req).then(response=>{
    if(response&&response.ok){const copy=response.clone();caches.open(CACHE).then(cache=>cache.put("./index.html",copy));}
    return response;
   });
   if(cached){
    event.waitUntil(network.then(()=>{}).catch(()=>{}));
    return cached;
   }
   try{return await network;}catch(_){return new Response("Internet connection required. Please reconnect and reload the app.",{status:503,headers:{"Content-Type":"text/plain; charset=utf-8"}});}
  })());
  return;
 }
 event.respondWith(caches.match(req).then(cached=>cached||fetch(req).then(response=>{
  if(response.ok){const copy=response.clone();caches.open(CACHE).then(cache=>cache.put(req,copy));}
  return response;
 })));
});