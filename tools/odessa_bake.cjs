// Offline orthographic bake. Run with Node.js and pngjs (see maps/ODESSA_01).
const fs = require("node:fs"), path = require("node:path");
const {PNG} = require("pngjs");
const src = process.argv[2] || "临时文件夹/敖德萨矿山基地";
const dest = "assets/maps/ODESSA_01", edits = "maps/ODESSA_01", debug = "Tester/Odessa";
for(const dir of [dest, edits, debug]) fs.mkdirSync(dir,{recursive:true});
fs.writeFileSync(edits+"/.gdignore","");
const out = (file, im) => fs.writeFileSync(file, PNG.sync.write(im, {deflateLevel:5}));
const png = (width,height) => new PNG({width,height});
const width=5120, height=3200, size=width*height, px=8;
const X = x=> (320+x)*px, Y = y=> (208-y)*px;
const read = name=>fs.readFileSync(path.join(src,name),"utf8");
const materials = {};
// Box-filter diffuse maps before sampling heavily tiled stone and gravel.
function mips(img) {
  const levels=[img];
  while(img.width>=4 && img.height>=4){
    const b=png(img.width>>1,img.height>>1),stride=4*img.width;
    for(let y=0;y<b.height;y++)for(let x=0;x<b.width;x++){
      const q=8*x+2*y*stride;
      for(let c=0;c<4;c++){
        let k=q+c;
        b.data[4*(x+y*b.width)+c]=(img.data[k]+img.data[k+4]+img.data[k+stride]+img.data[k+stride+4]+2)>>2;
      }
    }
    levels.push(b);img=b;
  }
  return levels;
}
let mat;
for(const line of read("敖德萨矿山基地.mtl").split(/\r?\n/)){
  if(line.startsWith("newmtl ")) mat=line.slice(7).trim();
  if(line.startsWith("map_Kd ")) materials[mat]=mips(PNG.sync.read(fs.readFileSync(path.join(src,line.slice(7).trim()))));
}

// A single Z buffer across all 19 meshes avoids tile-edge seams.
// Track the contributing instance so that a visible shed can be lifted
// off the terrain into a separate destructible sprite.
function surface() {
  return {color:png(width,height), z:new Float32Array(size).fill(-999), id:new Uint16Array(size)};
}
const ground=surface(), props=surface(), items=[];
const va=[],vt=[];
let obj, target, tex, material;
const min=Math.min,max=Math.max,floor=Math.floor;
function triangle(a,b,c,d,e,f) {
  const x=va[a],y=va[a+1],z=va[a+2], bx=va[b],by=va[b+1],cx=va[c],cy=va[c+1];
  const x0=max(0,Math.ceil(min(x,bx,cx)-.5)), x1=min(width-1,floor(max(x,bx,cx)-.5));
  const y0=max(0,Math.ceil(min(y,by,cy)-.5)), y1=min(height-1,floor(max(y,by,cy)-.5));
  if(x0>x1||y0>y1)return;
  const dx=bx-x,dy=by-y,hx=cx-x,hy=cy-y,det=dx*hy-dy*hx;
  if(Math.abs(det)<1e-7)return;
  const dz=va[b+2]-z, hz=va[c+2]-z;
  const sky=target===ground;
  const sx=px*(dz*hy-hz*dy)/det, sy=px*(hz*dx-dz*hx)/det;
  const lum=.69+.39*(.85-.09*sx-.53*sy)/Math.sqrt(1+sx*sx+sy*sy);
  const u=vt[d],v=vt[d+1],du=vt[e]-u,dv=vt[e+1]-v,hu=vt[f]-u,hv=vt[f+1]-v;
  let texel=tex?.[0];
  if(tex){
    const rho=Math.sqrt(Math.abs((du*hv-dv*hu)/det)*texel.width*texel.height);
    const lod=min(tex.length-1,max(0,Math.round(Math.log2(rho)+(sky ? .56 : -.45))));
    texel=tex[lod];
  }
  const data=target.color.data, tid=target.id, elev=target.z, image=texel?.data;
  for(let j=y0;j<=y1;j++)for(let i=x0;i<=x1;i++){
    const q=((i+.5-x)*hy-(j+.5-y)*hx)/det;
    if(q< -1e-6 || q>1.000001)continue;
    const r=((j+.5-y)*dx-(i+.5-x)*dy)/det;
    if(r< -1e-6 || q+r>1.000001)continue;
    const p=j*width+i, top=z+dz*q+hz*r;
    if(top<elev[p]-.0001)continue;
    let R=150,G=150,B=150;
    if(tex){
      const U=u+du*q+hu*r,V=v+dv*q+hv*r;
      const l=4*(floor((U-floor(U))*texel.width)+floor((V-floor(V))*texel.height)*texel.width);
      if(!sky && image[l+3]<80)continue;
      R=image[l];G=image[l+1];B=image[l+2];
    }
    const avg=(R+G+B)/3;
    data[4*p]=min(255,(R*.84+avg*.16)*lum);
    data[4*p+1]=min(255,(G*.84+avg*.16)*lum);
    data[4*p+2]=min(255,(B*.84+avg*.16)*lum);
    data[4*p+3]=255;
    elev[p]=top;tid[p]=obj.id;
  }
}
for(const ln of read("敖德萨矿山基地.obj").split("\n")){
  if(ln.startsWith("o ")){
    const name=ln.slice(2).trim(),id=Number(name.split("_").at(-1));
    obj={id,name,left:width,top:height,right:0,bottom:0,count:0};
    items[id]=obj;
    target=id<19?ground:props;
    // The game supplies the HQ art. Seal the mine interiors on this single plane.
    if(/_mainbase|_squle_base|_tika|_becon/.test(name))target=null;
  }else if(ln.startsWith("usemtl ")){
    material=ln.slice(7).trim();tex=materials[material];
    if(!tex && material!=="default_gray")throw Error("Missing "+material);
  }else if(ln.startsWith("v ")){
    const [x,y,z]=ln.slice(2).split(" ").map(Number);va.push(X(x),Y(y),z);
    if(obj.name.includes("_mainbase")){
      obj.xmin=min(obj.xmin??width,X(x));obj.ymin=min(obj.ymin??height,Y(y));
      obj.xmax=max(obj.xmax??0,X(x));obj.ymax=max(obj.ymax??0,Y(y));
    }
  }else if(ln.startsWith("vt ")){
    const [u,v]=ln.slice(3).split(" ").map(Number);vt.push(u,1-v);
  }else if(ln.startsWith("f ") && target && material!="ot_09_wv_shadow01"){
    const [a,d,b,e,c,f]=ln.slice(2).split(/[ /]/).map(Number);
    triangle(a*3-3,b*3-3,c*3-3,d*2-2,e*2-2,f*2-2);
  }
}
if(items.length!==863||va.length!==281419*3)throw Error("Unexpected F01 geometry");
const g=ground.color.data, o=props.color.data;
for(let i=0;i<size;i++)if(!ground.id[i] && ground.z[i]>-500)ground.id[i]=1;
let holes=0;
for(let p=0;p<size;p++){
  if(ground.z[p]<-500){
    // Project through tiny mesh gaps at cave portals; copy the closest cliff.
    holes++;
    for(let r=1;r<128;r++){
      const q=[p+r,p-r,p+r*width,p-r*width].find(q=>ground.id[q]);
      if(q!==undefined){g.copy(g,4*p,4*q,4*q+4);ground.z[p]=ground.z[q];break}
    }
  }
  if(!props.id[p]||props.z[p]<ground.z[p]-.04){props.id[p]=0;continue}
  const it=items[props.id[p]],x=p%width,y=floor(p/width);
  it.count++;it.left=min(it.left,x);it.right=max(it.right,x);it.top=min(it.top,y);it.bottom=max(it.bottom,y);
}
console.log("Uncovered samples",holes,"visible objects",items.filter(i=>i.count).length);
function preview(name,scale,fn){
  const image=png(width/scale,height/scale);
  for(let y=0;y<image.height;y++)for(let x=0;x<image.width;x++){
    const pos=(y*scale+floor(scale/2))*width+x*scale+floor(scale/2), q=4*(y*image.width+x);
    const col=fn(pos,x,y);
    for(let ch=0;ch<3;ch++)image.data[q+ch]=col[ch];
    image.data[q+3]=255;
  }
  out(debug+"/"+name+".png",image);
}
function composite(p){const src=props.id[p]?o:g;return src.subarray(p*4,p*4+3)}
preview("initial",4,composite);
preview("heights",4,p=>{let h=ground.z[p];return h<-500?[255,0,255]:[120+4*h,120+4*h,120+4*h]});
fs.writeFileSync(debug+"/items.json",JSON.stringify(items));

const z=ground.z;
const clamp=(v,l,h)=>min(h,max(l,v));
// Flatten the repeated rock albedo, retaining broad differences between
// substrates. All procedural detail uses global coordinates (no page seams).
function hash(x,y){
  let h=Math.imul(135663257,x)^Math.imul(214748357,y);
  h=Math.imul(h^(h>>>16),0x7feb352d);
  return ((h^(h>>>15))>>>0)/4294967296;
}
function noise(x,y){
  const a=floor(x),b=floor(y),u=x-a,v=y-b;
  return ((1-u)*hash(a,b)+u*hash(a+1,b))*(1-v)+((1-u)*hash(a,b+1)+u*hash(a+1,b+1))*v-.5;
}
const fine=new Uint8Array(size),block=new Float32Array(size);
for(let i=0;i<size;i++)fine[i]=(g[4*i]+2*g[4*i+1]+g[4*i+2])>>2;
const rad=23, count=2*rad+1;
for(let y=0;y<height;y++){
  const j=y*width;
  let total=0;
  for(let u=-rad;u<=rad;u++)total+=fine[j+max(0,u)];
  for(let x=0;x<width;x++){
    block[j+x]=total/(count*count);
    total+=fine[j+min(width-1,x+rad+1)]-fine[j+max(0,x-rad)];
  }
}
for(let x=0;x<width;x++){
  let total=0;
  for(let u=-rad;u<=rad;u++)total+=block[x+width*max(0,u)];
  for(let y=0;y<height;y++){
    const p=y*width+x, h=z[p];
    const lo=min(z[p-4*width]??h,z[p+4*width]??h,z[p-4]??h,z[p+4]??h);
    const hi=max(z[p-4*width]??h,z[p+4*width]??h,z[p-4]??h,z[p+4]??h);
    const cliff=clamp((hi-lo-.4)*.5,0,1),crest=clamp((h-lo-.65)*.44,0,1);
    const grain=clamp(fine[p]-total,-24,24);
    const grit=noise(x*.175,y*.23);
    const fault=noise(x/49,y/37)+noise(x/17,y/13)*.38+grit*.18;
    const dune=noise(x/154,y/81)+.54*fault;
    const rock=h>17?1:0;
    const vein=rock||cliff>.4;
    const band=Math.round((dune+fault*.23)*4);
    const cut=vein&&Math.abs(fault+.08)<.024 ? -14 : 0;
    const chalk=vein&&Math.abs(fault+.04)<.011 ? 8 : 0;
    const shade=cliff*(Math.floor((h+fault*.6)*1.4)%3===0?-15:0);
    const mid=130+(total-135)*.62+band*(vein?6:4)+cut+chalk+shade+crest*22;
    const tone=mid + Math.round(grain*(vein?.27:.135)/4)*4+Math.round(grit*4)*2;
    const warm=clamp((tone-95)/65,0,1);
    g[4*p]  =clamp(tone+9+warm*4,0,255);
    g[4*p+1]=clamp(tone-1,0,255);
    g[4*p+2]=clamp(tone-8-warm*11+max(0,136-tone)*.22,0,255);
    total+=block[x+min(height-1,y+rad+1)*width]-block[x+max(0,y-rad)*width];
  }
}
function offset(q,delta){
  for(let i=0;i<3;i++)g[4*q+i]=clamp(g[4*q+i]+delta,0,255);
}
// Short groups of broken rock with a dark north edge and light south lip.
for(let i=0;i<10500;i++){
  const cx=floor(hash(i,195)*width),cy=floor(hash(i,653)*height);
  const n=hash(i,355)*6;
  for(let j=0;j<n;j++){
    const x=cx+floor(45*hash(i,j+16))-22,y=cy+floor(25*hash(j+4,i))-12;
    if(x<10||y<10||x>=width-10||y>=height-10)continue;
    const r=(1+floor(hash(j+42,i)*3))*(z[x+y*width]>16?2:1);
    for(let dy=-r;dy<=r;dy++)for(let dx=-r;dx<=r;dx++){
      if(Math.abs(dx)+1.8*Math.abs(dy)>r*1.2)continue;
      offset(x+dx+(y+dy)*width,dy<0?-28:dy===0?-12:21);
    }
  }
}
// Vehicle traffic follows the valley axes. The distance field avoids a dark
// dot at each control point; track wear varies along the entire curve.
const traffic=new Float32Array(size).fill(1e4);
function road(points){
  for(let j=1;j<points.length;j++){
    const a=points[j-1],b=points[j];
    const x=a[0]*4,y=a[1]*4,dx=b[0]*4-x,dy=b[1]*4-y;
    const ll=dx*dx+dy*dy;
    for(let v=max(0,min(y,y+dy)-54);v<=min(height-1,max(y,y+dy)+54);v++)
      for(let u=max(0,min(x,x+dx)-54);u<=min(width-1,max(x,x+dx)+54);u++){
        const t=clamp(((u-x)*dx+(v-y)*dy)/ll,0,1);
        const p=v*width+u;
        traffic[p]=min(traffic[p],(u-x-dx*t)**2+(v-y-dy*t)**2);
      }
  }
}
road([[211,136],[251,158],[299,178],[328,206],[336,237],[325,272],[302,327],[293,368],[292,428],[330,476],[345,526],[373,573],[405,600],[468,629]]);
road([[299,178],[347,184],[401,177],[459,159],[540,190],[616,151],[659,118]]);
road([[904,86],[929,118],[923,163],[896,194],[935,247],[955,304],[977,345],[989,384],[986,429],[965,484],[963,538],[941,576],[881,614],[830,620],[758,604],[692,645],[653,667]]);
road([[941,576],[960,607],[1010,644],[1060,666]]);
road([[358,416],[414,401],[442,406],[466,448],[479,472],[459,524],[474,564],[507,586],[572,604],[622,590],[691,566],[748,542],[812,501],[853,417],[913,416]]);
for(let p=0;p<size;p++){
  if(traffic[p]>2450)continue;
  const x=p%width,y=floor(p/width),d=Math.sqrt(traffic[p]);
  const wear=noise(x/20,y/20)+.4*noise(x/5,y/4);
  const k=Math.abs(d-20);
  const a=clamp(.75+wear*1.28,0,1);
  offset(p,a*(d<38+wear*10?6:0));
  if(k<6+wear*4)offset(p,-a*(k<3?24:15));
  else if(k<8)offset(p,6*a);
}

// Terrain lighting: screen-up and slightly left cast direction, with short AO.


const dirs=[1,-1,width,-width];
const cast=new Float32Array(size);
for(let y=height-1;y>=0;y--)for(let x=0;x<width;x++){
  const p=y*width+x, n=p+width+(y%6===0?1:0);
  cast[p]=max(z[p],(cast[n]??-999)-.188);
  const shade=clamp((cast[p]-z[p])*.55,0,1);
  let ao=0;
  for(const d of dirs){
    ao+=clamp((z[p+d*12]-z[p]||0)*.33,0,1)+clamp((z[p+d*32]-z[p]||0)*.12,0,1);
  }
  let level=1.00-.25*shade-.038*ao;
  for(let i=0;i<3;i++){
    const k=4*p+i;
    g[k]=clamp((g[k]*.96+5)*level+(i===2?10:5)*shade,0,255);
  }
}
// Separate visible roofs only. Very small yard props stay in the ground pass.
const buildings=[];
for(const it of items){
  const w=it.right-it.left+1,h=it.bottom-it.top+1;
  if(it.count<830 || min(w,h)<24 || !/hangar|build|wall|gastnk|souko|mShed/i.test(it.name))continue;
  it.breakable=true;
  buildings.push(it);
}
const terrain=ground.color;
for(let p=0;p<size;p++){
  if(!props.id[p] || items[props.id[p]].breakable)continue;
  if(props.id[p]>=29&&props.id[p]<=32){
    const deck=items[props.id[p]],u=p%width-deck.left,v=floor(p/width)-deck.top;
    const trim=min(v,deck.bottom-floor(p/width));
    if(trim>=4&&trim<=6 && (u%30)<22){
      o[4*p]=179;o[4*p+1]=149;o[4*p+2]=90;
    }
  }
  const q=4*p;
  g[q]=o[q];g[q+1]=o[q+1];g[q+2]=o[q+2];g[q+3]=255;
}
// A second depth sweep gives static objects and bridges their contact shadows.
for(let y=height-1;y>=0;y--)for(let x=0;x<width;x++){
  const p=y*width+x, n=p+width+(y%6===0?1:0);
  const fixed=props.id[p]&&!items[props.id[p]].breakable;
  const h=fixed?props.z[p]:-999;
  cast[p]=max(h,(cast[n]??-999)-.19);
  const shade=clamp((cast[p]-max(h,z[p]))*.8,0,1);
  if(shade>0)for(let i=0;i<3;i++)g[p*4+i]*=1-.34*shade;
}
for(const it of buildings){
  const w=it.right-it.left+1,h=it.bottom-it.top+1;
  const image=png(w+12,h+30);
  it.x=it.left-6;it.y=it.top-15;it.w=image.width;it.h=image.height;
  it.file="object-"+it.id+".png";
  for(let y=0;y<h;y++)for(let x=0;x<w;x++){
    const p=(it.top+y)*width+it.left+x;
    if(props.id[p]!==it.id)continue;
    for(let d=1;d<=12;d++){
      const q=4*((15+y-d)*it.w+x+6-Math.round(d/6));
      image.data[q+3]=d<10?88:52;
    }
  }
  for(let y=0;y<h;y++)for(let x=0;x<w;x++){
    const p=(it.top+y)*width+it.left+x;
    if(props.id[p]===it.id)o.copy(image.data,4*((15+y)*it.w+x+6),p*4,p*4+4);
  }
  out(dest+"/"+it.file,image);
}
console.log("Buildings",buildings.length);
preview("lit",4,p=>props.id[p]&&items[props.id[p]].breakable?o.subarray(4*p,4*p+3):g.subarray(4*p,4*p+3));
const page=1024, pad=2;
const tiles=[],sheets=[];
let first=1;
for(let y=0;y<height;y+=page)for(let x=0;x<width;x+=page){
  const w=min(page,width-x),h=min(page,height-y);
  const im=png(w+2*pad,h+2*pad);
  for(let j=-pad;j<h+pad;j++){
    const row=4*(clamp(j+y,0,height-1)*width);
    for(let i=-pad;i<w+pad;i++){
      const q=row+4*clamp(i+x,0,width-1);
      g.copy(im.data,4*((j+pad)*im.width+i+pad),q,q+4);
    }
  }
  const file="ground-"+x/page+"-"+y/page+".png";
  out(dest+"/"+file,im);
  sheets.push({file,w,h,x,y,first});
  for(let j=0;j<h/32;j++)for(let i=0;i<w/32;i++)tiles[(j+y/32)*160+x/32+i]=first++;
}
fs.writeFileSync(debug+"/baked.json",JSON.stringify({sheets,tiles,buildings,first}));

// Layout coordinates below are in the 1280x800 survey, scaled x4 to texture
// pixels and x10 to battle units. Silhouette is deliberately simplified so
// AStarGrid2D and shell casts share compact axis-aligned walls.
const perimeter=[[125,50],[308,58],[332,0],[665,0],[690,51],[764,47],[804,26],[879,32],[885,0],[968,0],[976,60],[1030,53],[1050,70],[1268,62],[1276,210],[1212,257],[1217,300],[1175,375],[1178,466],[1136,528],[1150,751],[979,742],[937,800],[606,800],[592,750],[553,735],[464,762],[451,800],[310,800],[264,760],[253,716],[7,720],[4,589],[57,538],[85,400],[118,338],[140,224]];
const cap=[[489,337],[508,318],[569,295],[618,305],[696,373],[696,416],[665,478],[579,527],[495,470],[502,438],[537,409],[536,381]];
function inside(x,y,poly){
  let hit=false;
  for(let i=0,j=poly.length-1;i<poly.length;j=i++){
    const [a,b]=poly[i],[c,d]=poly[j];
    if((b>y)!=(d>y) && x<(c-a)*(y-b)/(d-b)+a)hit=!hit;
  }
  return hit;
}
const cliffs=[];
let prev={};
for(let y=0;y<800;y+=8){
  const row={};let u=-1;
  for(let x=0;x<=1280;x+=8){
    if(x<1280&&(!inside(x+4,y+4,perimeter)||inside(x+4,y+4,cap))){
      if(u<0)u=x;
    }else if(u>=0){
      const key=u+"-"+x;
      if(prev[key]){row[key]=prev[key];row[key][3]+=8}
      else {row[key]=[u,y,x-u,8];cliffs.push(row[key])}
      u=-1;
    }
  }
  prev=row;
}
// Gaps between ledges are ramps/bridge approaches. The deck and the ravine
// share one plane until the runtime supports simultaneous vertical routes.
cliffs.push([239,279,12,72],[252,449,14,29],[285,490,13,74],[312,567,12,43],
  [352,346,12,40],[373,320,15,36],[396,290,42,13],[464,238,17,41],[480,219,83,14],
  [622,195,51,13],[633,237,12,48],[698,222,103,12],[828,278,12,52],
  [853,183,13,26],[893,246,13,62],[953,170,12,58],[973,274,12,51],
  [1020,455,13,66],[1004,533,12,28],[902,517,12,38],[848,563,41,15],
  [749,596,64,11],[604,650,60,11],[511,656,29,12],[450,627,35,13],
  [377,519,14,43],[345,448,14,62],[918,442,13,51],[313,686,12,41]);
const hqs=items.filter(i=>i.name.includes("_mainbase"));
// Preserve original centres from the four OBJ footprints.
const bases=hqs.map(b=>{
  const x=Math.round((b.xmin+b.xmax)/8),y=Math.round((b.ymin+b.ymax)/8);
  return [x<640?(y<400?"A":"B"):(y<400?"Z":"Y"),x,y];
});
const goals=[[616,151],[302,327],[414,401],[853,417],[973,494],[692,645]];
const asset="../../assets/maps/ODESSA_01/";
const layer=(name,body,hide=false)=>'<objectgroup name="'+name+'"'+(hide?' visible="0"':'')+'>\n'+body.join("\n")+'\n</objectgroup>';
let uid=1;
const anchor=(name,x,y)=>'<object id="'+uid+++'" name="'+name+'" x="'+(x*4)+'" y="'+(y*4)+'"><point/></object>';
let xml=['<?xml version="1.0" encoding="UTF-8"?>',
  '<map version="1.10" orientation="orthogonal" renderorder="right-down" width="160" height="100" tilewidth="32" tileheight="32" infinite="0">',
  '<properties><property name="lightAngle" type="float" value="-10"/></properties>'];
for(const s of sheets)xml.push(`<tileset firstgid="${s.first}" name="${s.file}" tilewidth="32" tileheight="32" margin="2" columns="32" tilecount="${s.w*s.h/1024}"><image source="${asset+s.file}" width="${s.w+4}" height="${s.h+4}"/></tileset>`);
xml.push(`<tileset firstgid="${first}" name="Odessa structures" tilewidth="384" tileheight="512" columns="0" tilecount="${buildings.length}" objectalignment="bottomleft"><grid orientation="orthogonal" width="1" height="1"/>`);
buildings.forEach((b,i)=>xml.push(`<tile id="${i}"><image width="${b.w}" height="${b.h}" source="${asset+b.file}"/></tile>`));
xml.push('</tileset>','<layer name="Ground" locked="1" width="160" height="100"><data encoding="csv">',Array.from({length:100},(_,i)=>tiles.slice(i*160,i*160+160).join(",")).join(",\n"),'</data></layer>');
xml.push(layer("Buildings",buildings.map((b,i)=>`<object id="${uid++}" name="${b.name}" gid="${first+i}" x="${b.x}" y="${b.y+b.h}" width="${b.w}" height="${b.h}"><properties><property name="hp" type="int" value="${b.w>200?50000:20000}"/></properties></object>`)));
xml.push(layer("Cliffs",cliffs.map(([x,y,w,h])=>`<object id="${uid++}" x="${x*4}" y="${y*4}" width="${w*4}" height="${h*4}"/>`),true));
for(const side of [0,1])xml.push(layer(side?"East HQ":"West HQ",bases.filter(a=>Number(a[1]>640)===side).sort((a,b)=>a[2]-b[2]).map(args=>anchor(...args))));
xml.push(layer("Objectives",goals.map(([x,y],i)=>anchor(i+1,x,y))),"</map>");
fs.writeFileSync(edits+"/ODESSA_01.tmx",xml.join("\n")+"\n");
console.log("HQ",bases,"cliffs",cliffs.length);
