// The three cases with their lid open: a base with two wells, a lid with two bowls, the hinge between them. Included by bake.cpp after buds.h.
#pragma once
// Where an earbud sits, for the one on the viewer's left: turned, tilted (lower end to the front) and leaning around its middle, made smaller, put there.
// The apps use the same numbers (BudsCaseScene).
struct Seat{double yaw,pitch,roll,scale;P3 mid,at;
 // A place in the case, seen from the earbud's own mesh.
 P3 back(P3 p)const{auto r=[](double g){double a=g*M_PI/180;return std::pair<double,double>{cos(a),sin(a)};};auto[cp,sp]=r(pitch);auto[cr,sr]=r(roll);auto[cy,sy]=r(yaw);double x=(p.x-at.x)/scale,y=(p.y-at.y)/scale,z=(p.z-at.z)/scale;
  double b=cp*y+sp*z;z=-sp*y+cp*z;y=b;b=cr*x+sr*y;y=-sr*x+cr*y;x=b;b=cy*x-sy*z;z=sy*x+cy*z;x=b;return{mid.x+x,mid.y+y,mid.z+z};}};
// A hollow given by its outlines at several depths, each a middle and a round line made of a few waves, blended in between.
struct Loft{static constexpr int M=8;struct Ring{double h,x,z,a[M+1],b[M+1];};std::vector<Ring> r;bool on=false;/* goes on above its first outline the way it is going */
 double operator()(double x,double h,double z)const{size_t i=0;while(i+2<r.size()&&h>r[i+1].h)i++;const Ring&p=r[i],&q=r[i+1];double t=std::max((h-p.h)/(q.h-p.h),on&&!i?-9.:0.);if(t>1)t=1+.6*(1-std::exp((1-t)/.6));auto w=[&](double a,double b){return a+(b-a)*t;};
  double X=x-w(p.x,q.x),Z=z-w(p.z,q.z),g=atan2(Z,X),R=w(p.a[0],q.a[0]),D=0;for(int m=1;m<=M;m++){double c=cos(m*g),s=sin(m*g),A=w(p.a[m],q.a[m]),B=w(p.b[m],q.b[m]);R+=A*c+B*s;D+=m*(B*c-A*s);}R=std::max(R,1.);double l=len(X,Z),m0=std::max(1.,w(p.a[0],q.a[0])),k=sst(.1,.95,l/R);R=m0+(R-m0)*k;return (l-R)/std::sqrt(1+k*std::min(4.,D*D/(R*R)));}};
static inline double smax(double a,double b,double k){return -smin(-a,-b,k);}
// A well (or a bowl in the lid): a shallow part with a round bottom and, in the base, the deep hole for the stem.
struct Hollow{Loft wide,hole;double floor,round,joint,low,lowRound;Hollow(const std::string&f){FILE*i=fopen(f.c_str(),"r");int a,b;if(!i||fscanf(i,"%lf %lf %lf %lf %lf %d %d",&floor,&round,&joint,&low,&lowRound,&a,&b)!=7){puts(f.c_str());exit(1);}for(int k=0;k<a+b;k++){Loft::Ring g;fscanf(i,"%lf %lf %lf",&g.h,&g.x,&g.z);for(int m=0;m<=Loft::M;m++)fscanf(i,"%lf %lf",&g.a[m],&g.b[m]);(k<a?wide:hole).r.push_back(g);}fclose(i);hole.on=true;}
 double operator()(double x,double h,double z)const{double d=smax(wide(x,h,z),h-floor,round);return hole.r.empty()?d:smin(d,smax(hole(x,h,z),h-low,lowRound),joint);}};
// The seated earbud's distance on a grid.
struct Seated{static constexpr double C=1.5;P3 a{-126,-100,-54};int X=88,Y=134,Z=72;std::vector<float> g,way,arc;
 Seated(const F&bud,const Seat&s):g(X*Y*Z){std::vector<std::thread> t;for(int w=0;w<6;w++)t.emplace_back([&,w]{for(int k=w;k<Z;k+=6)for(int j=0;j<Y;j++)for(int i=0;i<X;i++){P3 q=s.back({a.x+i*C,a.y+j*C,a.z+k*C});g[(k*Y+j)*X+i]=bud(q.x,q.y,q.z)*s.scale;}});for(auto&h:t)h.join();way=g;for(int k=0;k<Z;k++)for(int i=0;i<X;i++)for(int j=Y-2;j>=0;j--)way[(k*Y+j)*X+i]=std::min(way[(k*Y+j)*X+i],way[(k*Y+j+1)*X+i]);calm(way);}
 // Takes the grooves of the earbud out of a grid, so that a hollow made from it is smooth. What sticks out keeps its room.
 void calm(std::vector<float>&v)const{const std::vector<float> was=v;for(int n=0;n<12;n++){auto b=v;const int s[3]={1,X,X*Y};for(int k=1;k<Z-1;k++)for(int j=1;j<Y-1;j++)for(int i=1;i<X-1;i++){int o=(k*Y+j)*X+i;float q=0;for(int e:s)q+=b[o-e]+b[o+e];v[o]=std::min(was[o],b[o]*.4f+q*.1f);}}}
 // The lid closes over it: the place it takes up seen from the lid, over the whole way.
 void lid(double AY,double AZ){arc=g;std::vector<std::thread> t;for(int w=0;w<6;w++)t.emplace_back([&,w]{for(int k=w;k<Z;k+=6)for(int j=0;j<Y;j++)for(int i=0;i<X;i++){double y=a.y+j*C-AY,z=a.z+k*C-AZ;float&o=arc[(k*Y+j)*X+i];for(int d=3;d<=66;d+=3){double c=cos(d*M_PI/180),q=sin(d*M_PI/180),u=AY+c*y-q*z,v=AZ+q*y+c*z;if(u<a.y+3||v<a.z+3||v>a.z+(Z-3)*C)continue;o=std::min(o,float(at(g,a.x+i*C,u,v)));}}});for(auto&h:t)h.join();calm(arc);}
 double shut(double x,double y,double z)const{return at(arc,x,y,z);}
 double out(double x,double y,double z)const{return at(way,x,y,z);}
 double operator()(double x,double y,double z)const{return at(g,x,y,z);}
 double at(const std::vector<float>&g,double x,double y,double z)const{double u=std::clamp((-std::fabs(x)-a.x)/C,1.,X-2.01),v=std::clamp((y-a.y)/C,1.,Y-2.01),w=std::clamp((z-a.z)/C,1.,Z-2.01);int i=u,j=v,k=w;u-=i;v-=j;w-=k;auto G=[&](int p,int q,int r){return double(g[((k+r)*Y+j+q)*X+i+p]);};auto L=[](double a,double b,double t){return a+(b-a)*t;};
  return L(L(L(G(0,0,0),G(1,0,0),u),L(G(0,1,0),G(1,1,0),u),v),L(L(G(0,0,1),G(1,0,1),u),L(G(0,1,1),G(1,1,1),u),v),w);}};
static void opened(const CaseShape&s,const F&bud,const Seat&seat,const char*name){Box C(load(s.file));Seated sits(bud,seat);sits.lid(s.line-s.pin[0],s.pin[1]-C.p[2]);const std::string own=std::string("w_")+(name+5);const Hollow well(own+"_base.txt"),bowl(own+"_lid.txt");const double L=s.line,HALF=.6,D=C.p[2];
 // The pin the lid turns around, in the back wall, above the line; the metal's upper edge; how far the middle piece reaches around the pin, and the room it gets.
 const double AY=L-s.pin[0],AZ=-D+s.pin[1],LEAF=s.leaf,TOP=s.hinge[0]-s.hinge[2]/2,REACH=len(TOP-AY,s.pin[1])+.6;
 auto pill=[](double x,double y,double w,double h,double R){return len(std::max(std::fabs(x)-w/2+R,0.),std::max(std::fabs(y)-h/2+R,0.))-R;};
 double up=L-s.notch[0]+s.notch[2]/2,down=s.notch[0]+s.notch[2]/2-L;
 auto dent=[&](double x,double y,double z){if(z<0||std::fabs(x)>s.notch[1]/2+6)return 0.;double u=L-y,k=1-sst(-4.2,1,pill(x,y-s.notch[0],s.notch[1]+2,s.notch[2]+2,7));return k*(u>0?2.6*(1-.72*std::min(1.,u/up)):2.*(1-std::min(1.,-u/down)));};
 auto plate=[&](double y,double z){return pill(z+3.9,y+1,18,37,9);};auto metal=[&](double x,double y){return pill(x,y-s.hinge[0],s.hinge[1],s.hinge[2],s.hinge[3]);};
 F skin=[&](double x,double y,double z){double d=C.all(x,y,z)+dent(x,y,z);if(s.tips&&x>100)d+=.9*(1-sst(-3,.3,plate(y,z)));return d;};
 // The lid's half of the hinge lies flush in its rim, over the whole width: in front a straight edge, on the ones with a button a roof.
 auto rim=[&](double x,double z){const double a=std::fabs(x),R=s.tips&&!s.plain?2.6:4.6,front=s.tips&&!s.plain?-27.6-.19*std::log1p(std::exp((a-14)/2))*2:-D+11.6,u=a-s.hinge[1]/2+R,v=z-front+R;return len(std::max(u,0.),std::max(v,0.))+std::min(std::max(u,v),0.)-R;};
 // Where the middle piece turns: round about the pin, and down along the back; the lid's plate goes on under the pin.
 auto slot=[&](double x,double y,double z){const double r=len(y-AY,z-AZ)-REACH,under=std::max(L-3.7-y,AZ+1.1-z);return std::max(std::fabs(x)-LEAF-.8,std::min(std::max(r,-under),std::max(z-AZ-1.1,AY-y)));};
 // Never less room than the earbud needs, and always a wall.
 F wells=[&](double x,double y,double z){return smin(smax(well(-std::fabs(x),y-L,z),C.all(x,y,z)+3,3),sits.out(x,y,z)-.7,12);},roof=[&](double x,double y,double z){return smax(smin(smax(bowl(-std::fabs(x),L-y,z),C.all(x,y,z)+3,3),sits.shut(x,y,z)-.7,8),2.4-smax(len(y-AY,z-AZ)-REACH,std::fabs(x)-LEAF,10),5);};
 // The middle piece of the hinge stands on the base; the lid has a slot it swings around in.
 F leaf=[&](double x,double y,double z){double b=smin(len(y-AY,z-AZ)-4.4,z-AZ-.4,1.5);return smax(smax(smax(smax(skin(x,y,z),b,.4),TOP+.1-y,.5),y-L-3,.8),std::fabs(x)-LEAF,.5);};
 F base=[&](double x,double y,double z){double d=smax(skin(x,y,z),L+HALF-y,1.6);d=smax(d,-wells(x,y,z),2.2);if(z<-20)d=std::min(d,leaf(x,y,z));return d;};
 F lid=[&](double x,double y,double z){double d=smax(skin(x,y,z),y-L+HALF,1.6);d=smax(d,-roof(x,y,z),2.2);if(z<-20){d=smax(d,-slot(x,y,z),.8);if(z<AZ+3)d=smax(d,len(y-AY,z-AZ)>0&&y>AY?len(y-AY,z-AZ)-s.pin[0]-.45:-9.,.8);}return d;};
 for(int top=0;top<2;top++){const F&f=top?lid:base;Mesh m;N n=[&](P3 p){return grad(f,p,.7);};
  P3 a{-130,top?-100.:L-20,-52},b{130,top?L+4:102,52};nets(m,f,f,n,a,b,s.cell,0);for(auto&v:m.v){for(int k=0;k<3;k++){double d=std::clamp(f(v.p.x,v.p.y,v.p.z),-.5,.5);P3 q=grad(f,v.p,.25);v.p={v.p.x-q.x*d*.8,v.p.y-q.y*d*.8,v.p.z-q.z*d*.8};}v.n=n(v.p);
   // Deep in the wells it gets darker.
   if(!top)v.ao*=1-.55*sst(4,62,v.p.y-L)*(1-sst(1,6,wells(v.p.x,v.p.y,v.p.z)));}
  thin(m,.03,9,[&](P3 p){return (p.z<21-D&&std::fabs(p.x)<s.hinge[1]/2+3&&std::fabs(p.y-L)<(top?24:12))||std::fabs(p.y-L)<1.4&&C.all(p.x,p.y,p.z)>-7||(s.tips&&p.z<-28&&std::fabs(len(p.x,p.y-24.6)-14)<1.6)||(p.z>0&&std::fabs(pill(p.x,p.y-s.notch[0],s.notch[1]-1,s.notch[2]-1,7))<4&&C.all(p.x,p.y,p.z)>-5);});
  // Metal is the middle piece with the strip under it, and the lid's half: the ears behind, the plate in the rim, the slot.
  split(m,[&](P3 p){if(p.z>-20||std::fabs(p.y-L)>30)return 99.;const double flush=std::max({metal(p.x,p.y),p.z+D-4,-1.3-C.all(p.x,p.y,p.z)});if(!top)return std::min(flush,p.y-L-.3);
   return std::min({flush,std::max(rim(p.x,p.z),L-HALF-.9-p.y),std::max(std::fabs(slot(p.x,p.y,p.z))-.25,.8-roof(p.x,p.y,p.z))});},3);
  // Dark in the slits beside the middle piece and in the room it turns in.
  for(auto&v:m.v){if(v.part!=3)continue;const double in=C.all(v.p.x,v.p.y,v.p.z),side=std::fabs(std::fabs(v.p.x)-LEAF);if((side<1.2&&std::fabs(v.n.x)>.6)||(top&&side>1.2&&std::fabs(slot(v.p.x,v.p.y,v.p.z))<.4&&std::fabs(v.p.x)<LEAF))v.ao*=1-.7*sst(-.1,-1.2,in);}
  if(top)hair(m,[&](P3 p){return std::fabs(p.y-L)>1.3||p.z>-20?1e9:rim(p.x,p.z);},.2,0,0,.55);
  // The shell and what lies in it meet in a fine line on the rim.
  hair(m,[&](P3 p){return std::fabs(p.y-L)>1.3?1e9:C.all(p.x,p.y,p.z)+5;},.22,0,0,.62);
  if(s.tips&&!top){split(m,[&](P3 p){return p.x>100&&C.all(p.x,p.y,p.z)>-4?plate(p.y,p.z):99.;},3,0);if(!s.plain)hair(m,[&](P3 p){return p.z<-28?len(p.x,p.y-24.6)-14:99.;},.3,0,0,.6);}
  for(auto&v:m.v)if(v.part==3)v.v=1;m.solid=m.i.size();
  if(!top){auto below=[&](double x,double w,double h,int part,double lift){patch(m,skin,n,{x,0,0},{0,1,0},{1,0,0},{0,0,1},pill2(w,h),part,lift,80);};below(0,37.4,13.8,3,.25);below(0,35.4,11.8,2,.5);below(0,27,2.4,3,.75);
   if(s.tips){for(double x:{-54.6,54.7,63.7,72.7}){size_t b=m.v.size();below(x,5.9,5.9,2,.3);for(;b<m.v.size();b++)m.v[b].v=2;}for(double y:{-10.4,8.6})patch(m,skin,n,{0,y,-3.9},{1,0,0},{0,0,1},{0,1,0},pill2(12.4,13.8),2,.3,110);}
   patch(m,skin,n,{0,s.light,0},{0,0,1},{1,0,0},{0,1,0},pill2(4.6,4.6),4,.3,30);lettering(m,skin,n,s.letters);}
  if(top){double base_=9,buds=9;int at[2]={0,0};for(int g=0;g<=112;g+=2){double c=cos(g*M_PI/180),q=sin(g*M_PI/180);for(auto&v:m.v){double y=v.p.y-AY,z=v.p.z-AZ,Y=AY+c*y-q*z,Z=AZ+q*y+c*z;if(v.p.y<L-1||g>2){double d=base(v.p.x,Y,Z);if(d<base_)base_=d,at[0]=g;}P3 b=seat.back({-std::fabs(v.p.x),Y,Z});double d=bud(b.x,b.y,b.z)*seat.scale;if(d<buds)buds=d,at[1]=g;}}printf("%s: opening, lid to base %.2f (%d degrees), to earbuds %.2f (%d)\n",name,base_,at[0],buds,at[1]);}
  write(m,(std::string(name)+(top?"_lid":"_base")).c_str(),0,0);}
 double wall=-99;for(int k=0;k<sits.Z;k++)for(int j=0;j<sits.Y;j++)for(int i=0;i<sits.X;i++)if(sits.g[(k*sits.Y+j)*sits.X+i]<0)wall=std::max(wall,C.all(sits.a.x+i*1.5,sits.a.y+j*1.5,sits.a.z+k*1.5));printf("%s: earbud ends %.2f inside the shell\n",name,-wall);
 printf("%s: axis y %.2f z %.2f\n",name,AY,AZ);}
static constexpr Seat SEAT_TIPS{41,29.1,-3.7,.8202,{-65.25,-.89,42.04},{-64.2,-14.2,8.8}},SEAT_PRO3{42,15.4,-9.9,.8207,{-52.39,-1.06,47.17},{-56.7,-18.9,5.1}},SEAT_OPEN{59,-1.1,-10.3,.8218,{-49.77,.05,26.52},{-45.6,-19.6,-6.2}};
static void opentips(bool third){Scene S(1,load(third?"p3.txt":"t3.txt"));Pro2 K(S,third);opened(third?PRO3:TIPS,[&](double x,double y,double z){return std::min(K.body(x,y,z),K.cup(x,y,z));},third?SEAT_PRO3:SEAT_TIPS,third?"case_pro3":"case_tips");}
static void openopen(){Scene S(0,load("o3.txt"));Open K{S};opened(OPEN,[&](double x,double y,double z){return K.body(x,y,z);},SEAT_OPEN,"case_open");}
