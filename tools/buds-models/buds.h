// The earbuds with and without silicone tips and their cases, with everything on them. Included by bake.cpp after its helpers.
// Places are read off in the same picture as the solids (280 wide, turned by 0, 45, 90 … degrees).
#pragma once
// A closed outline turned around an axis: way along the axis, distance from it. Negative inside.
struct Turned{std::vector<std::pair<double,double>> e;
 double operator()(double s,double q)const{double best=1e9;bool in=false;for(size_t i=0,j=e.size()-1;i<e.size();j=i++){double ax=e[j].first,ay=e[j].second,bx=e[i].first-ax,by=e[i].second-ay,px=s-ax,py=q-ay,l=bx*bx+by*by,t=l>0?std::clamp((px*bx+py*by)/l,0.,1.):0;
   // The axis itself is no edge.
   if(!(e[j].second<=0&&e[i].second<=0))best=std::min(best,len(px-t*bx,py-t*by));if((e[i].second>q)!=(ay>q)&&s<ax+(q-ay)/(e[i].second-ay)*bx)in=!in;}return in?-best:best;}};
static std::vector<std::pair<double,double>> curve(const std::vector<std::pair<double,double>>&k,int n){std::vector<std::pair<double,double>> o;int m=k.size();for(int i=0;i+1<m;i++)for(int j=0;j<n;j++){double t=double(j)/n;auto a=k[std::max(i-1,0)],b=k[i],c=k[i+1],d=k[std::min(i+2,m-1)];auto f=[&](double a,double b,double c,double d){return .5*(2*b+(c-a)*t+(2*a-5*b+4*c-d)*t*t+(3*b-a-3*c+d)*t*t*t);};o.push_back({f(a.first,b.first,c.first,d.first),f(a.second,b.second,c.second,d.second)});}o.push_back(k.back());return o;}
// A line finer than the triangles: cut on both sides, one after the other. g: how far off its middle, with a sign.
static void hair(Mesh&m,const std::function<double(P3)>&g,double half,int part,int only,double ao){split(m,[&](P3 p){return g(p)-half;},9,only);split(m,[&](P3 p){return g(p)+half;},only,9);for(auto&v:m.v)if(v.part==9){v.part=part;v.ao*=ao;}}
// Fewer corners, judged by the solid's own slope; the slope the light sees comes back afterwards.
static void lean(Mesh&m,const F&f,const N&nor,double error,double longest,const std::function<bool(P3)>&keep={}){for(auto&v:m.v)v.n=grad(f,v.p,.25);thin(m,error,longest,keep);for(auto&v:m.v)v.n=nor(v.p);}
// A pill on the surface: its middle, which way it is long and wide, and how much.
struct Spot{P3 m,u,w;double U,W;double operator()(P3 p)const{P3 d{p.x-m.x,p.y-m.y,p.z-m.z};if(len(d.x,d.y,d.z)>U)return 99;double R=W/2;return len(std::max(std::fabs(d.x*u.x+d.y*u.y+d.z*u.z)-U/2+R,0.),std::fabs(d.x*w.x+d.y*w.y+d.z*w.z))-R;}};
// Both generations with silicone tips; [third] is the newer one, whose head and tip sit at another angle.
struct Pro2{using F2=std::function<double(P3)>;const Scene&S;P3 t{-48.3,-18.4,64.6},n,u,v;Turned tip;bool third;
 // Pressed in along the stem, where one squeezes it.
 static constexpr double PRESS=1.485,DEEP=1.05;
 Pro2(const Scene&s,bool third=false):S(s),third(third){double a=.9118,b=.39;if(third)t={-35.35,-24.12,71.67},a=.6093,b=.0417;n={cos(b)*sin(a),sin(b),cos(b)*cos(a)};u={cos(a),0,-sin(a)};v={n.y*u.z-n.z*u.y,n.z*u.x-n.x*u.z,n.x*u.y-n.y*u.x};
  // The silicone cup: outer side, lip, the way in down to the grille; then its hollow back with the neck it sits on.
  auto e=curve({{0,27.1},{.7,27.7},{8,28.3},{16,27.6},{24,25.4},{30,22.4},{34.6,19},{37.2,16.4},{37.9,14.2},{37.2,12.4},{34,11.4},{28,10.6},{24,10.2}},10);
  mouth=e.size();e.push_back({24,0});floor=e.size();e.push_back({-6,0});e.push_back({-6,16.5});e.push_back({9,16.5});for(auto&k:curve({{10.5,19},{10,23},{6,25.6},{.8,26.3},{0,26.6},{0,27.1}},6))e.push_back(k);tip.e=e;}
 size_t mouth,floor;
 // The cup's surface itself, turned on a lathe: its rim is a clean circle.
 void lathe(Mesh&m,const F&all)const{const int Q=88;auto&e=tip.e;int E=e.size(),b=m.v.size();
  for(int i=0;i<E;i++){auto a=e[i];if(i==(int)floor)continue;auto p=e[i?i-1:E-1],q=e[(i+1)%E];if(i==(int)mouth-1)q=a;if(i==(int)floor+1)p=a;if(i==0)p=e[E-2];double ds=q.first-p.first,dq=q.second-p.second,l=len(ds,dq);double ns=-dq/l,nq=ds/l;
   for(int k=0;k<Q;k++){double t=k*2*M_PI/Q,c=cos(t),g=sin(t);auto w=[&](double P3::*f){return t0(f)+n.*f*a.first+(u.*f*c+v.*f*g)*a.second;};P3 pt{w(&P3::x),w(&P3::y),w(&P3::z)};auto d=[&](double P3::*f){return n.*f*ns+(u.*f*c+v.*f*g)*nq;};P3 nn=norm({d(&P3::x),d(&P3::y),d(&P3::z)});
    double ao=shade(all,pt,nn);if(i<(int)mouth&&a.first<37.3&&a.second<12.5)ao*=1-.85*sst(0,11,37.3-a.first);if(i>(int)floor)ao*=a.first<=.8?.7:.2;m.v.push_back({pt,nn,ao,1});}}
  auto row=[&](int i){return b+(i>(int)floor?i-1:i)*Q;};auto band=[&](int i,int j){for(int k=0;k<Q;k++){int g=(k+1)%Q;tri(m,row(i)+k,row(j)+k,row(j)+g);tri(m,row(i)+k,row(j)+g,row(i)+g);}};
  for(int i=0;i+1<(int)mouth;i++)band(i,i+1);for(int i=floor+1;i+1<E;i++)band(i,i+1);
  // The grille at the bottom of the way in.
  int c=m.v.size();for(int k=-1;k<Q;k++){P3 pt=k<0?P3{t.x+n.x*24.3,t.y+n.y*24.3,t.z+n.z*24.3}:P3{m.v[row(mouth-1)+k].p.x+n.x*.3,m.v[row(mouth-1)+k].p.y+n.y*.3,m.v[row(mouth-1)+k].p.z+n.z*.3};m.v.push_back({pt,n,k<0?.8:.4,2,1});}for(int k=0;k<Q;k++)tri(m,c,c+1+k,c+1+(k+1)%Q);}
 double t0(double P3::*f)const{return t.*f;}
 P3 loc(double x,double y,double z)const{x-=t.x;y-=t.y;z-=t.z;return{x*u.x+y*u.y+z*u.z,x*v.x+y*v.y+z*v.z,x*n.x+y*n.y+z*n.z};}
 double cup(double x,double y,double z)const{P3 l=loc(x,y,z);return tip(l.z,len(l.x,l.y));}
 // Around the stem: 0 is the outer side, a quarter turn towards the other earbud.
 double around(P3 p)const{const double*s=&S.B.p[1];double k=p.y-60;return atan2((p.x-s[0]-s[2]*k)/s[4],-(p.z-s[1]-s[3]*k)/s[5]);}
 double press(P3 p)const{if(p.y<4||p.y>64)return 0;double a=around(p)-PRESS;if(std::fabs(a)>1)return 0;double g=len(std::max(std::fabs(p.y-33.5)-14.2,0.),a*15.4)-7.2;return DEEP*(1-sst(-4,.6,g))*(1-.55*std::min(1.,std::pow(a*15.4/7.2,2)));}
 // The two metal strips around the lower edge: outer and inner.
 double strip(P3 p)const{double a=around(p);auto part=[&](double mid,double half){double d=std::remainder(a-mid,2*M_PI);return len(std::max(std::fabs(d)*15.4-half*15.4+1.6,0.),std::max(std::fabs(p.y-74.1)-1.1,0.))-1.6;};return p.y<60?99:third?std::min(part(-.34,1.05),part(2.82,1.03)):std::min(part(-.21,1.05),part(2.95,1.03));}
 double slot(P3 p)const{if(p.y<60)return 99;double d=around(p)+(third?.43:.3);return len(std::max(std::fabs(d)*15.4-4.3,0.),p.y-74)-1.05;}
 double body(double x,double y,double z)const{P3 p{x,y,z};double d=S.B.body(x,y,z)+press(p)+.7*(1-sst(-1,.5,strip(p)));double s=loc(x,y,z).z+2.6;return -smin(-d,-s,5);}
 // The softened slope of the whole and what is pressed into it.
 P3 slope(P3 p)const{F2 f=[&](P3 q){double s=loc(q.x,q.y,q.z).z+2.6;return -smin(-(S.soft(q.x,q.y,q.z)+press(q)),-s,5);};const double e=1.2;P3 g=norm({f({p.x+e,p.y,p.z})-f({p.x-e,p.y,p.z}),f({p.x,p.y+e,p.z})-f({p.x,p.y-e,p.z}),f({p.x,p.y,p.z+e})-f({p.x,p.y,p.z-e})});
  // The lower edge is a crisp one.
  double w=sst(66,72,p.y);if(w<=0)return g;auto b=[&](double x,double y,double z){return S.B.body(x,y,z);};P3 h=norm({b(p.x+.5,p.y,p.z)-b(p.x-.5,p.y,p.z),b(p.x,p.y+.5,p.z)-b(p.x,p.y-.5,p.z),b(p.x,p.y,p.z+.5)-b(p.x,p.y,p.z-.5)});return norm({g.x+(h.x-g.x)*w,g.y+(h.y-g.y)*w,g.z+(h.z-g.z)*w});}
  // A pill seen in the picture at an angle.
 double pill(P3 p,double deg,double x,double y,double w,double h,double turn,double side)const{double a=deg*M_PI/180,c=cos(a),s=sin(a);if((-p.x*s+p.z*c)*1.<side)return 99;double X=p.x*c+p.z*s+S.cx-x,Y=p.y+140-y,r=turn*M_PI/180,U=X*cos(r)+Y*sin(r),W=-X*sin(r)+Y*cos(r),R=std::min(w,h)/2;return len(std::max(std::fabs(U)-w/2+R,0.),std::max(std::fabs(W)-h/2+R,0.))-R;}
 double outer(P3 p)const{static const Spot o{{-78.5,-48.6,-3.2},{.171,-.813,.557},{.961,.013,-.276},42,15.5};if(third)return o(p);return pill(p,181.4,216,111.8,16.2,38.6,-4,-5);}
 double sensor(P3 p)const{static const Spot a{{-26.4,-13.6,47.4},{-.522,.821,.233},{.500,.073,.863},28,11.2},b{{-76.9,-56,81.5},{.856,.489,.166},{-.516,.821,.243},19,12.4};if(third)return std::min(a(p),b(p));return pill(p,1.4,59,96,26,12,33,40);}
 double top(P3 p)const{static const Spot o{{-63.1,-76.2,51.2},{.960,.162,-.230},{.239,-.042,.970},28,8.6};if(third)return o(p);if(p.y>-55)return 99;P3 A{-79.5,0,47.4},B{-64,0,42.4};double bx=B.x-A.x,bz=B.z-A.z,k=std::clamp(((p.x-A.x)*bx+(p.z-A.z)*bz)/(bx*bx+bz*bz),0.,1.);return len(p.x-A.x-k*bx,p.z-A.z-k*bz)-3.6;}
 // The fine line where the two halves of the body meet.
 double seam(P3 p)const{return loc(p.x,p.y,p.z).z+12.5;}
};
static constexpr double APART=9;
static void pro(bool third){Scene S(1,load(third?"p3.txt":"t3.txt"));Pro2 K(S,third);Mesh m;F body=[&](double x,double y,double z){return K.body(x,y,z);},all=[&](double x,double y,double z){return std::min(K.body(x,y,z),K.cup(x,y,z));};
 nets(m,body,all,[&](P3 p){return K.slope(p);},{-128,-90,-45},{8,84,112},1.35,0);
 split(m,[&](P3 p){return K.outer(p);},2);split(m,[&](P3 p){return K.sensor(p);},2,0);split(m,[&](P3 p){return K.top(p);},2,0);split(m,[&](P3 p){return K.strip(p);},3,0);split(m,[&](P3 p){return K.slot(p);},2,3);
 hair(m,[&](P3 p){return K.seam(p);},.2,0,0,.75);hair(m,[&](P3 p){return p.y-71.6;},.2,0,0,.75);
 lean(m,body,[&](P3 p){return K.slope(p);},.02,6);
 // Which sensors are fine grilles, and from where their dots are counted: 1 from the front, 2 from above.
 for(auto&v:m.v)if(v.part==2)v.v=v.p.y<-60?2:v.p.z<20&&v.p.y<20?1:0;
 K.lathe(m,all);
 // Polished: the flat look mirrors in it too.
 for(auto&v:m.v)if(v.part==3)v.v=2;
 // Room between the two tips when both stand side by side.
 if(third)for(auto&v:m.v)v.p.x-=APART;
 m.solid=m.i.size();write(m,third?"earbud_pro3":"earbud_tips",0,0);}
static void pro2(){pro(false);}
static void pro3(){pro(true);}
// Earbud without tips: the body of o3.txt, open at the front, with everything on it. Places read off in the same way.
struct Open{using F2=std::function<double(P3)>;const Scene&S;
 double around(P3 p)const{const double*s=&S.B.p[1];double k=p.y-60;return atan2((p.x-s[0]-s[2]*k)/s[4],-(p.z-s[1]-s[3]*k)/s[5]);}
 // Off the middle of a shape seen in the picture at an angle, along its own two axes. False: on the other side.
 bool seen(P3 p,double deg,double x,double y,double turn,double side,double&U,double&W)const{double a=deg*M_PI/180,c=cos(a),s=sin(a);if(-p.x*s+p.z*c<side)return false;double X=p.x*c+p.z*s+S.cx-x,Y=p.y+140-y,r=turn*M_PI/180;U=X*cos(r)+Y*sin(r);W=-X*sin(r)+Y*cos(r);return true;}
 static double box(double u,double v,double w,double h,double R){double a=std::fabs(u)-w/2+R,b=std::fabs(v)-h/2+R;return len(std::max(a,0.),std::max(b,0.))+std::min(std::max(a,b),0.)-R;}
 // The opening towards the ear: an oval bowl with the grille at its bottom.
 double bowl(P3 p)const{double u,w;if(!seen(p,315,82.8,120.2,15,10,u,w))return 99;return (len(u/12.4,w/20.4)-1)*14;}
 double outer(P3 p)const{double u,w;return seen(p,180,201.9,95.8,-10,-6,u,w)?box(u,w,16.4,31,6.6):99;}
 double sensor(P3 p)const{double u,w;return seen(p,0,86.2,106,33,30,u,w)?box(u,w,15.6,10.4,5.2):99;}
 // On the top edge, along a line from the outer side to the front.
 double top(P3 p)const{if(p.y>-48)return 99;const P3 A{-81.5,-61,47},B{-53,-73,51.7};P3 u=norm({B.x-A.x,B.y-A.y,B.z-A.z}),n=norm({-.32,-.86,.40});double k=u.x*n.x+u.y*n.y+u.z*n.z;u=norm({u.x-n.x*k,u.y-n.y*k,u.z-n.z*k});P3 v{n.y*u.z-n.z*u.y,n.z*u.x-n.x*u.z,n.x*u.y-n.y*u.x},q{p.x-(A.x+B.x)/2,p.y-(A.y+B.y)/2,p.z-(A.z+B.z)/2};
  return box(q.x*u.x+q.y*u.y+q.z*u.z,q.x*v.x+q.y*v.y+q.z*v.z,31,9.6,3.8);}
 double press(P3 p)const{if(p.y<-4||p.y>56)return 0;double a=(around(p)-1.22)*16.4;if(std::fabs(a)>14)return 0;double g=len(std::max(std::fabs(p.y-24.7)-12.6,0.),a)-6.4;return 1.05*(1-sst(-4,.6,g))*(1-.5*std::min(1.,a*a/41));}
 double rim(P3 p,double mid,double half,double tall)const{return p.y<58?99:box(std::remainder(around(p)-mid,2*M_PI)*16.4,p.y-68.9,half*2,tall,tall/2);}
 // Two contacts at the lower edge, and the plate with the microphone's slot on the outer side.
 double metal(P3 p)const{return std::min({rim(p,-2.36,6.9,5.4),rim(p,2.12,6.2,5.4),rim(p,-.27,7,5)});}
 double slot(P3 p)const{return rim(p,-.27,4.6,2.1);}
 double dents(P3 p)const{return press(p)+3.4*(1-sst(-3.4,.6,bowl(p)))+.5*(1-sst(-.9,.4,metal(p)));}
 double body(double x,double y,double z)const{P3 p{x,y,z};return S.B.body(x,y,z)+dents(p);}
 P3 slope(P3 p)const{const double e=1.5,h=.6;auto g=[&](const F2&f,double e){return P3{(f({p.x+e,p.y,p.z})-f({p.x-e,p.y,p.z}))/(2*e),(f({p.x,p.y+e,p.z})-f({p.x,p.y-e,p.z}))/(2*e),(f({p.x,p.y,p.z+e})-f({p.x,p.y,p.z-e}))/(2*e)};};
  P3 a=norm(g([&](P3 q){return S.soft(q.x,q.y,q.z);},e)),b=norm(g([&](P3 q){return S.B.body(q.x,q.y,q.z);},.5)),d=g([&](P3 q){return dents(q);},h);double w=sst(64,71,p.y);
  return norm({a.x+(b.x-a.x)*w+d.x,a.y+(b.y-a.y)*w+d.y,a.z+(b.z-a.z)*w+d.z});}
};
static void openbud(){Scene S(0,load("o3.txt"));Open K{S};Mesh m;F body=[&](double x,double y,double z){return K.body(x,y,z);};N slope=[&](P3 p){return K.slope(p);};
 nets(m,body,body,slope,{-128,-88,-45},{8,84,112},1.2,0);
 split(m,[&](P3 p){return K.bowl(p)+2.6;},2);split(m,[&](P3 p){return K.outer(p);},2,0);split(m,[&](P3 p){return K.sensor(p);},2,0);split(m,[&](P3 p){return K.top(p);},2,0);split(m,[&](P3 p){return K.metal(p);},3,0);split(m,[&](P3 p){return K.slot(p);},2,3);
 lean(m,body,slope,.02,6);
 for(auto&v:m.v){if(v.part==2)v.v=K.top(v.p)<.5?2:K.sensor(v.p)<.5||v.p.y>50?0:1;if(v.part==3)v.v=1;}
 m.solid=m.i.size();write(m,"earbud_open",0,0);}
static std::vector<std::pair<double,double>> pill2(double w,double h){return pill(w,h,std::min(w,h)/2,0,false);}
// The two cases, closed. What differs between them, in the picture's units.
struct CaseShape{const char*file,*mesh;double line;/* where the lid begins */double notch[3];/* middle, width, height of the dent for the finger */double hinge[4];/* middle, width, height, corner */double leaf;/* half the width of the hinge's middle piece */double light,cell;bool tips;bool plain=false;double letters=0;/* no button on the back */double pin[2]={8.47,4.};/* what the lid turns around: how far above the line, how far in from the back */};
// The gap between lid and base: the strip along the line is taken out and the edges go inwards, a little rounded, to a dark bottom.
static void gap(Mesh&m,int strip,double line,double half,const N&out){std::map<std::pair<int,int>,int> uses;std::vector<int> keep;std::vector<std::array<int,3>> gone;
 for(size_t k=0;k<m.i.size();k+=3){int a=m.i[k],b=m.i[k+1],c=m.i[k+2];if(m.v[a].part==strip){gone.push_back({a,b,c});uses[{a,b}]++;uses[{b,c}]++;uses[{c,a}]++;}else keep.insert(keep.end(),{a,b,c});}
 m.i=keep;const double in[]={0,.05,.2,1.6,1.6},at[]={1,.6,.36,.36,0},ao[]={1,.98,.85,.5,.45},turn[]={0,.5,.5,.2,0};std::map<int,int> first;
 auto ring=[&](int a){auto&id=first[a];if(!id){id=m.v.size();Vtx q=m.v[a];P3 n=out(q.p);double l=len(n.x,n.z);P3 h{n.x/l,0,n.z/l};double t=std::clamp((q.p.y-line)/half,-1.,1.);
   for(int r=0;r<5;r++){Vtx v=q;v.part=0;v.v=0;v.p={q.p.x-h.x*in[r],line+t*half*at[r],q.p.z-h.z*in[r]};v.n=r?norm({h.x*(1-turn[r]*.95),-t*turn[r],h.z*(1-turn[r]*.95)}):q.n;v.ao=q.ao*ao[r];m.v.push_back(v);}}return id;};
 for(auto&f:gone)for(int e=0;e<3;e++){int a=f[e],b=f[(e+1)%3];if(uses.count({b,a}))continue;int A=ring(a),B=ring(b);for(int r=0;r<4;r++){tri(m,A+r,B+r,B+r+1);tri(m,A+r,B+r+1,A+r+1);}}
 // Corners only the strip had go.
 std::vector<int> to(m.v.size(),-1);std::vector<Vtx> v;for(int&c:m.i){if(to[c]<0){to[c]=v.size();v.push_back(m.v[c]);}c=to[c];}m.v=v;}
// The two lines on the back, laid onto the shell; y: the upper baseline. Light gray: the shell's own white in deep shade.
static void lettering(Mesh&m,const F&skin,const N&n,double y){FILE*i=fopen("lettering.txt","r");int V,T;if(!i||fscanf(i,"%d %d",&V,&T)!=2){puts("lettering.txt");exit(1);}int base=m.v.size();for(int k=0;k<V;k++){double u,v;fscanf(i,"%lf %lf",&u,&v);P3 p{-u,y+v,-70};while(p.z<0&&skin(p.x,p.y,p.z)>0)p.z+=.05;P3 q=n(p);m.v.push_back({{p.x+q.x*.12,p.y+q.y*.12,p.z+q.z*.12},q,.3,0});}
 for(int k=0;k<T;k++){int a,b,c;fscanf(i,"%d %d %d",&a,&b,&c);a+=base;b+=base;c+=base;tri(m,a,b,c);}fclose(i);}
static void closedcase(const CaseShape&s){Box C(load(s.file));Mesh m;const double L=s.line;auto pill=[](double x,double y,double w,double h,double R){return len(std::max(std::fabs(x)-w/2+R,0.),std::max(std::fabs(y)-h/2+R,0.))-R;};
 // Deepest where the lid begins, so that a finger finds its edge.
 double up=L-s.notch[0]+s.notch[2]/2,down=s.notch[0]+s.notch[2]/2-L;
 auto notch=[&](double x,double y,double z){if(z<0||std::fabs(x)>s.notch[1]/2+6||y<L-up-4||y>L+down+4)return 0.;double u=L-y,k=1-sst(-4.2,1,pill(x,y-s.notch[0],s.notch[1]+2,s.notch[2]+2,7));return k*(u>0?2.6*(1-.72*std::min(1.,u/up)):2.*(1-std::min(1.,-u/down)));};
 auto plate=[&](double y,double z){return pill(z+3.9,y+1,18,37,9);};auto hinge=[&](double x,double y){return pill(x,y-s.hinge[0],s.hinge[1],s.hinge[2],s.hinge[3]);};
 F dents=[&](double x,double y,double z){double d=notch(x,y,z);if(s.tips&&x>100)d+=.9*(1-sst(-3,.3,plate(y,z)));return d;};
 F f=[&](double x,double y,double z){double d=C.all(x,y,z)+dents(x,y,z);if(z<-28)d+=.6*(1-sst(-1,.4,hinge(x,y)));return d;};
 N out=[&](P3 p){return grad([&](double x,double y,double z){return C.all(x,y,z);},p,1.2);};
 N n=[&](P3 p){P3 g=out(p),h{0,0,0};{const double e=.5;auto D=[&](double x,double y,double z){return dents(x,y,z);};h={(D(p.x+e,p.y,p.z)-D(p.x-e,p.y,p.z))/(2*e),(D(p.x,p.y+e,p.z)-D(p.x,p.y-e,p.z))/(2*e),(D(p.x,p.y,p.z+e)-D(p.x,p.y,p.z-e))/(2*e)};}
  return norm({g.x+p.x/C.p[0]*.10+h.x,g.y+(p.y-C.p[3])/C.p[1]*.07+h.y,g.z+h.z});};
 nets(m,f,f,n,{-130,-100,-52},{130,102,52},s.cell,0);
 auto back=[](P3 p){return p.z<-28;};
 split(m,[&](P3 p){return back(p)?hinge(p.x,p.y):99.;},3);
 // The hinge is one leaf between two ears: fine slits part them.
 hair(m,[&](P3 p){double a=std::fabs(p.x);return !back(p)||a<s.leaf?1e9:p.y-L;},.4,2,3,1);hair(m,[&](P3 p){return !back(p)||p.y<L?1e9:std::fabs(p.x)-s.leaf;},.3,2,3,1);
 if(s.tips){split(m,[&](P3 p){return p.x>100?plate(p.y,p.z):99.;},3,0);if(!s.plain)hair(m,[&](P3 p){return back(p)?len(p.x,p.y-24.6)-14:99.;},.3,0,0,.6);}
 // The notch lies in the shade, above the gap and below it, most of all under its upper edge.
 for(auto&v:m.v)if(v.part==0&&v.p.z>0){double k=1-sst(-3.2,-1.2,pill(v.p.x,v.p.y-s.notch[0],s.notch[1]+2,s.notch[2]+2,7));v.ao*=1-k*(.48-.14*sst(L-up,L-up*.3,v.p.y)-.06*sst(L-1,L+1,v.p.y));}
 // Satin, not polished.
 for(auto&v:m.v)if(v.part==3)v.v=1;
 const double HALF=.6;split(m,[&](P3 p){return std::fabs(p.y-L)<3?p.y-L-HALF:p.y<L?-9.:9.;},10,0);split(m,[&](P3 p){return p.y-L+HALF;},0,10);
 lean(m,f,n,.025,11,[&](P3 p){return (p.z>0&&pill(p.x,p.y-s.notch[0],s.notch[1]+7,s.notch[2]+7,9)<0)||(s.tips&&p.x>100&&plate(p.y,p.z)<1);});
 m.solid=m.i.size();{int left=0;for(size_t k=0;k<m.i.size();k+=3)left+=m.v[m.i[k]].part!=10;m.solid=left*3;}
 gap(m,10,L,HALF,out);
 F skin=[&](double x,double y,double z){return C.all(x,y,z);};auto below=[&](double x,double w,double h,int part,double lift){patch(m,skin,n,{x,0,0},{0,1,0},{1,0,0},{0,0,1},pill2(w,h),part,lift,80);};
 below(0,37.4,13.8,3,.25);below(0,35.4,11.8,2,.5);below(0,27,2.4,3,.75);
 if(s.tips){for(double x:{-54.6,54.7,63.7,72.7}){size_t b=m.v.size();below(x,5.9,5.9,2,.3);for(;b<m.v.size();b++)m.v[b].v=2;}
  for(double y:{-10.4,8.6})patch(m,f,n,{0,y,-3.9},{1,0,0},{0,0,1},{0,1,0},pill2(12.4,13.8),2,.3,110);}
 patch(m,f,n,{0,s.light,0},{0,0,1},{1,0,0},{0,1,0},pill2(4.6,4.6),4,.3,30);
 lettering(m,skin,n,s.letters);
 write(m,s.mesh,0,0);}
static const CaseShape TIPS={"ct.txt","case_tips",-33,{-34,110,14.6},{-36.9,112,23.8,7},31.5,-1.2,1.1,true,false,-16.2,{9.28,4.2}},PRO3={"c3.txt","case_pro3",-36.3,{-37.3,110,14.6},{-40.2,112,23.8,7},31.5,-4.5,1.1,true,true,-19.5},
 OPEN={"co.txt","case_open",-34.8,{-35,92,13.2},{-39,100,24.4,8},23.5,-16.4,1.1,false,false,-16};
static void pro2case(){closedcase(TIPS);}
static void pro3case(){closedcase(PRO3);}
static void opencase(){closedcase(OPEN);}
