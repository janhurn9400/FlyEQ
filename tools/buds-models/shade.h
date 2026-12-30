#include "model.h"
struct C3{double r,g,b;};
static C3 mix(C3 a,C3 b,double t){return{a.r+(b.r-a.r)*t,a.g+(b.g-a.g)*t,a.b+(b.b-a.b)*t};}
static double sst(double a,double b,double x){double t=std::clamp((x-a)/(b-a),0.,1.);return t*t*(3-2*t);}
static P3 norm(P3 v){double l=len(v.x,v.y,v.z);return{v.x/l,v.y/l,v.z/l};}
// The room: lamps that stand still while the thing turns. Direction in view space (y down, z to the viewer).
static double room(P3 d,double soft){double az=std::atan2(d.x,d.z)*180/M_PI,el=std::asin(std::clamp(-d.y,-1.,1.))*180/M_PI;
 auto box=[&](double a,double w,double e0,double e1,double s){s+=soft;return sst(a-w-s,a-w+s,az)*(1-sst(a+w-s,a+w+s,az))*sst(e0-s,e0+s,el)*(1-sst(e1-s,e1+s,el));};
 double v=.28+.30*sst(-30,70,el);
 v+=4.2*box(56,11,-34,52,6)+3.0*box(-60,9,-30,46,6);            // two tall windows in front
 v+=2.2*box(103,14,-60,62,10)+1.9*box(-103,14,-60,62,10);          // two strips behind, they draw the edges
 v+=3.4*sst(50-soft,66+soft,el);                                 // the ceiling
 return v;}
enum{WHITE,DARK,MESH,METAL,RUBBER,GROOVE,LED};
struct Decal{double ang,x,y,w,h,rot;int mat;};   // seen at this angle: middle, width, height, turn
struct Scene{int kind;Bud B;Box C;double cx,th;std::vector<Decal> D;std::vector<float> gr;std::vector<double> dz;static constexpr int GX=71,GY=91,GZ=86;double line=107;C3 led{.12,.86,.23};
 Scene(int k,const V&p):kind(k&3),B((k&3)<2?p:V(NP+1,1.),(k&3)==1),C((k&3)==2?p:V(13,1.)),cx((k&3)==2?p[11]:p[0]),th(p.back()){
  if(kind==1)D={{180,215,109.5,14.5,38.5,-3,DARK},{0,48.5,85,13,41,-60,MESH},{90,194,137,9,11.5,22,DARK}};
  if(kind==0)D={{180,197.5,98,14,31,-9,DARK},{-30,88.5,121,21,37.5,12,DARK},{0,85,106,11,16,-55,DARK},{999,155,73,0,0,0,DARK},{45,0,209.5,14,5.6,0,METAL},{225,0,209.5,14,5.6,0,METAL}};
  if(kind==2&&k<4)D={{0,cx,106,110,8.6,0,GROOVE},{0,cx,139,5.4,5.4,0,LED},{180,cx,104.5,108,19,0,METAL}},line=107;
  if(k>=4)D={{0,cx,105.4,94,11,0,GROOVE},{0,cx,125,6,6,0,LED},{180,cx,104.5,92,17,0,METAL}},line=105.6,led={.43,.85,.52};
  if(kind<2){ // A softened copy of the shape gives the slopes the light sees: no dents where two solids meet.
   gr.resize(GX*GY*GZ);for(int k=0;k<GZ;k++)for(int j=0;j<GY;j++)for(int i=0;i<GX;i++)gr[(k*GY+j)*GX+i]=B.body(-130+2*i,-90+2*j,-60+2*k);
   const int st[3]={1,GX,GX*GY},sz[3]={GX,GY,GZ};const double sg=4.2;for(int ax=0;ax<3;ax++){auto o=gr;for(int k=0;k<GZ;k++)for(int j=0;j<GY;j++)for(int i=0;i<GX;i++){int c[3]={i,j,k};double a=0,w=0;for(int d=-11;d<=11;d++){int q=c[ax]+d;if(q<0||q>=sz[ax])continue;double e=exp(-d*d/(2*sg*sg));a+=e*o[(k*GY+j)*GX+i+d*st[ax]];w+=e;}gr[(k*GY+j)*GX+i]=a/w;}}}
  for(auto&d:D){double z0=0;if(kind<2){double a=d.ang*M_PI/180,c=cos(a),s=sin(a),X=d.x-cx,Y=d.y-140;if(d.x==0){const double*q=&B.p[1];X=(q[0]+q[2]*(Y-60))*c+(q[1]+q[3]*(Y-60))*s;}z0=-999;for(double z=130;z>-130;z-=.5)if(B.body(X*c-z*s,Y,X*s+z*c)<0){z0=z;break;}}dz.push_back(z0);}}
 double soft(double x,double y,double z)const{double u=(x+130)/2,v=(y+90)/2,w=(z+60)/2;int i=std::clamp((int)floor(u),0,GX-2),j=std::clamp((int)floor(v),0,GY-2),k=std::clamp((int)floor(w),0,GZ-2);u=std::clamp(u-i,0.,1.);v=std::clamp(v-j,0.,1.);w=std::clamp(w-k,0.,1.);
  auto g=[&](int a,int b,int c){return (double)gr[((k+c)*GY+j+b)*GX+i+a];};auto l=[&](int c){return (g(0,0,c)*(1-u)+g(1,0,c)*u)*(1-v)+(g(0,1,c)*(1-u)+g(1,1,c)*u)*v;};return l(0)*(1-w)+l(1)*w;}
 double hole(double x,double y,double z)const{const double*t=&B.p[TIP];x-=t[0];y-=t[1];z-=t[2];double s=x*B.tn.x+y*B.tn.y+z*B.tn.z,u=x*B.tu.x+y*B.tu.y+z*B.tu.z,v=x*B.tv.x+y*B.tv.y+z*B.tv.z;return ell({u,v,s-t[7]-1.5},10.5,14,13);}
 // The body ends where the cup sits on it.
 double core(double x,double y,double z)const{double d=B.body(x,y,z);if(!B.tip)return d;const double*t=&B.p[TIP];double s=(x-t[0])*B.tn.x+(y-t[1])*B.tn.y+(z-t[2])*B.tn.z;return std::max(d,s-1.2);}
 double bud(double x,double y,double z)const{double d=core(x,y,z);if(!B.tip)return d;double c=B.cup(x,y,z);c=-smin(-c,hole(x,y,z),3);return std::min(d,c);}
 double obj(double x,double y,double z)const{return kind==2?C.all(x,y,z):bud(x,y,z);}
 double dec(const Decal&d,P3 p,P3 n,double&up)const{if(d.ang==999){P3 A{-82,-60,52},E{30,-14,6},v{p.x-A.x,p.y-A.y,p.z-A.z};double t=std::clamp((v.x*E.x+v.y*E.y+v.z*E.z)/(E.x*E.x+E.y*E.y+E.z*E.z),0.,1.);up=0;return len(v.x-t*E.x,v.y-t*E.y,v.z-t*E.z)-5.6;}double a=d.ang*M_PI/180,c=cos(a),s=sin(a);if(-n.x*s+n.z*c<(kind==2?.5:.02))return 9;double X=p.x*c+p.z*s+cx,x=d.x;
  if(d.x==0){const double*q=&B.p[1];double u=d.y-140-60;x=(q[0]+q[2]*u)*c+(q[1]+q[3]*u)*s+cx;}
  if(kind<2&&std::fabs(-p.x*s+p.z*c-dz[&d-&D[0]])>13)return 9;double u=X-x,v=p.y+140-d.y,r=d.rot*M_PI/180,uu=u*cos(r)+v*sin(r),vv=-u*sin(r)+v*cos(r);up=vv/d.h*2;
  bool round=kind==0&&d.ang==-30;if(round){double k=len(uu/d.w*2,vv/d.h*2);return (k-1)*d.w/2;}
  double R=std::min(d.w,d.h)/2;if(d.mat==METAL&&kind==2)R=3.5;return len(std::max(std::fabs(uu)-d.w/2+R,0.),std::max(std::fabs(vv)-d.h/2+R,0.))-R;}
 // Colour of the picture point (280 wide), a = cover.
 // st: 0 real, 1 drawn; crisp: how hard the steps between the tones are.
 double st=0,crisp=0;mutable double dummy=0;
 C3 at(double px,double py,double t,double&a,double*depth=nullptr)const{double c=cos(t+th),s=sin(t+th),X=px-cx,Y=py-140;a=0;
  auto f=[&](double z,bool&m){double x=X*c-z*s,zz=X*s+z*c;double u=obj(x,Y,zz);m=false;if(kind<2){double v=obj(-x,Y,zz);if(v<u){u=v;m=true;}}return u;};
  double z=135,d;bool m;int n=0;for(;;){d=f(z,m);if(d<.02)break;z-=std::max(d*.75,.04);if(z<-135||++n>900)return{0,0,0};}
  a=1;if(depth)*depth=z;auto F=[&](double x,double y,double zz){return obj(m?-x:x,y,zz);};double x=X*c-z*s,zz=X*s+z*c,h=.35;
  P3 N=norm({F(x+h,Y,zz)-F(x-h,Y,zz),F(x,Y+h,zz)-F(x,Y-h,zz),F(x,Y,zz+h)-F(x,Y,zz-h)});
  P3 q{m?-x:x,Y,zz},nl{m?-N.x:N.x,N.y,N.z};
  bool cup=kind==1&&B.cup(q.x,q.y,q.z)<core(q.x,q.y,q.z);
  if(kind<2&&!cup){double e=1.5;P3 g=norm({soft(q.x+e,q.y,q.z)-soft(q.x-e,q.y,q.z),soft(q.x,q.y+e,q.z)-soft(q.x,q.y-e,q.z),soft(q.x,q.y,q.z+e)-soft(q.x,q.y,q.z-e)});N={m?-g.x:g.x,g.y,g.z};}
  double ao=1;{double w=1;for(double e:{3.,6.,11.,18.}){double g=F(x+N.x*e,Y+N.y*e,zz+N.z*e);ao-=std::max(0.,e-g)/e*.24*w;w*=.85;}ao=std::max(ao,.12);}
  if(kind==2){N=norm({N.x+x/C.p[0]*.10,N.y+(Y-C.p[3])/C.p[1]*.07,N.z});}
  P3 n2{N.x*c+N.z*s,N.y,-N.x*s+N.z*c};double cs=std::max(n2.z,.02);P3 r{2*cs*n2.x,2*cs*n2.y,2*cs*n2.z-1};double fr=.04+.96*std::pow(1-cs,5);fr=std::min(fr,.42);
  double up=-n2.y,dif=.815+.085*up+.05*cs+.02*n2.x;dif*=.35+.65*ao;dif*=.86+.14*std::pow(cs,.5);
  double refl=room(r,kind==2?7:cup?20:16)*(.4+.6*ao);
  C3 col{dif*.985,dif*.99,dif};double spec=fr*refl*.95;
  if(st>0){double e=.34-.30*crisp,lt=(dif-.56)/.36;double sh=sst(.5-e,.5+e,lt);sh=std::max(sh,sst(.4,1,crisp)*(.72+.28*sst(.0,.75,lt)));C3 d=mix({.835,.852,.895},{.932,.940,.960},sh);col=mix(col,d,st);
   double mid=2.0,w=1.1-.88*crisp,am=sst(mid-w,mid+w,refl);spec+=(am*.075-spec)*st;dif+=(d.g-dif)*st;}
  auto put=[&](double k,C3 b,double sp){col=mix(col,b,k);spec=spec+(sp-spec)*k;};
  double w=.45;
  if(kind==2){double l=std::fabs(q.y+140-line);put((1-sst(.25,1.1,l))*.55,{dif*.62,dif*.63,dif*.66},spec*.6);}
  for(auto&e:D){if(cup)break;double up2=0,g=dec(e,q,nl,up2);double k=1-sst(-w,w,g);
   if(e.mat==DARK&&kind==0&&e.ang==-30){double k2=1-sst(0,4.5,g);put(k2*.45,{dif*.62,dif*.62,dif*.64},spec*.4);}
   if(k<=0)continue;double in=sst(-2.2,0,g);
   switch(e.mat){case DARK:{double v=.075+.05*in*(up2<0?0:1);v+=(.235-v)*st;put(k,{v,v,v+.006},spec*.45);break;}
    case MESH:{double v=.13+.05*in*(up2<0?0:1);v+=(.235-v)*st;put(k,{v,v,v+.006},spec*.4);break;}
    case GROOVE:{double v=dif*(.74+.14*sst(-1,1,up2));v+=(.70-v)*st*.8;put(k,{v,v*1.005,v*1.02},spec*.5);break;}
    case LED:put(k,led,spec*.4);break;
    case METAL:{double rr=room(r,14);double v=.40+.10*rr;v+=(.68-v)*st*.7;if(kind==0)v=.60+.10*rr-.42*in;put(k,{v,v,v*1.02},0);break;}}}
  if(kind==1){double bd=core(q.x,q.y,q.z),cu=B.cup(q.x,q.y,q.z);const double*tp=&B.p[TIP];double sx=(q.x-tp[0])*B.tn.x+(q.y-tp[1])*B.tn.y+(q.z-tp[2])*B.tn.z;
   if(cu<bd){put((1-sst(.6,1.7,bd))*.9,{.30,.30,.315},spec*.3);double ho=hole(q.x,q.y,q.z);double k=1-sst(.3,2.2,ho);col={col.r*.985,col.g*.985,col.b*.99};spec*=.55;double in=sst(2.5,8,tp[7]-sx);put(k,mix({dif*.72,dif*.72,dif*.74},{.10,.10,.105},in),.0);
     put((1-sst(.8,2.2,sx))*.0,{.3,.3,.31},0);}
   else {double k=1-sst(.7,1.9,cu);put(k,{.30,.30,.315},spec*.3);}
   // The metal ring just above the end of the stem.
   double yy=q.y+140;double k=sst(210.6,211.4,yy)*(1-sst(214.8,215.5,yy));if(k>0){double rr=room({r.x,r.y*.3,r.z},22);double v=.07+.42*rr*std::pow(cs,1.5);v+=(.69+.1*(rr>1.6)-v)*st*.85;put(k,{v,v,v*1.02},0);}}
  col.r+=spec;col.g+=spec;col.b+=spec;auto tone=[&](double v){double q=v<.8?v:.8+.2*(1-std::exp(-(v-.8)/.2));return q+(std::min(v,1.)-q)*st;};return{tone(col.r),tone(col.g),tone(col.b)};}
};

// One picture, G wide, premultiplied. line: strength of the thin contour, also where one part stands in front of another.
static void sprite(const Scene&S,double t,int G,std::vector<float>&o,double line,double wide){const int Q=2,H=G*Q;std::vector<float> c(H*H*4,0),d(H*H,-999);auto par=[&](auto f){std::vector<std::thread> th;for(int w=0;w<8;w++)th.emplace_back([&,w]{for(int j=w;j<H;j+=8)f(j);});for(auto&x:th)x.join();};
 par([&](int j){double y=(j+.5)*280/H;if(y<40||y>243)return;for(int i=0;i<H;i++){double a,z=-999;C3 k=S.at((i+.5)*280/H,y,t,a,&z);if(a>0){float*p=&c[(j*H+i)*4];p[0]=k.r;p[1]=k.g;p[2]=k.b;p[3]=1;d[j*H+i]=z;}}});
 std::vector<float> e=c;if(line>0)par([&](int j){double R=wide*Q;int n=ceil(R)+1;if(j<n||j>=H-n)return;for(int i=n;i<H-n;i++)if(c[(j*H+i)*4+3]>0){double b=0;for(int v=-n;v<=n;v++)for(int u=-n;u<=n;u++){double q=std::clamp(R+.5-len(u,v),0.,1.);if(q>b){float z=d[(j+v)*H+i+u];if(S.kind==2?z<-900:d[j*H+i]-z>9)b=q;}}
   if(b>0){float*p=&e[(j*H+i)*4];double k=b*line;const double L[3]={.68,.70,.745};for(int h=0;h<3;h++)p[h]+=(std::min((double)p[h],L[h])-p[h])*k;}}});
 o.assign(G*G*4,0);for(int j=0;j<H;j++)for(int i=0;i<H;i++)for(int h=0;h<4;h++)o[(j/Q*G+i/Q)*4+h]+=e[(j*H+i)*4+h]/(Q*Q);}
struct Style{double st,crisp,line,wide;};
static const Style STYLES[4]={{0,0,0,0},{.55,.0,.25,.8},{1,.35,.8,.9},{1,.8,1,1.3}};
