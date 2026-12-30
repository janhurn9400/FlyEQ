// Smooth solids for the earbuds and the case. Units: a picture 280 wide, origin on the turning axis, y down, z to the viewer at angle 0.
#pragma once
#include <vector>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <algorithm>
#include <thread>
#include <functional>
using V=std::vector<double>;
struct P3{double x,y,z;};
static inline double smin(double a,double b,double k){double h=std::max(k-std::fabs(a-b),0.)/k;return std::min(a,b)-h*h*h*k/6;}
static inline double len(double a,double b){return std::sqrt(a*a+b*b);}
static inline double len(double a,double b,double c){return std::sqrt(a*a+b*b+c*c);}
struct Rot{double m[9];};
static Rot rot(double a,double b,double c){double ca=cos(a),sa=sin(a),cb=cos(b),sb=sin(b),cc=cos(c),sc=sin(c);
 return{{ca*cb,ca*sb*sc-sa*cc,ca*sb*cc+sa*sc, sa*cb,sa*sb*sc+ca*cc,sa*sb*cc-ca*sc, -sb,cb*sc,cb*cc}};}
static inline P3 mulT(const Rot&r,double x,double y,double z){const double*m=r.m;return{m[0]*x+m[3]*y+m[6]*z,m[1]*x+m[4]*y+m[7]*z,m[2]*x+m[5]*y+m[8]*z};}
static inline double ell(P3 p,double a,double b,double c){double k0=len(p.x/a,p.y/b,p.z/c),k1=len(p.x/(a*a),p.y/(b*b),p.z/(c*c));return k1<1e-9?-std::min(a,std::min(b,c)):k0*(k0-1)/k1;}
// parameters: 0 axis x, 1..8 stem (x,z,lean x,lean z,rx,rz,bottom,top), 9 blend stem, then per ellipsoid 10 (pos3, radii3, angles3, blend),
// then cut (dir2, depth, round), then tip (pos3, dir2, back r, front r, length, round, oval)
const int NE=4,E0=10,CUT=E0+NE*10,TIP=CUT+4,NP=TIP+10;
struct Bud{V p;bool tip;Rot r[NE];P3 cn,tn,tu,tv;
 Bud(const V&q,bool t):p(q),tip(t){for(int i=0;i<NE;i++){const double*e=&p[E0+i*10];r[i]=rot(e[6],e[7],e[8]);}
  auto dir=[](double a,double b){return P3{cos(b)*sin(a),sin(b),cos(b)*cos(a)};};cn=dir(p[CUT],p[CUT+1]);tn=dir(p[TIP+3],p[TIP+4]);
  double l=len(tn.x,tn.z);tu={tn.z/l,0,-tn.x/l};tv={tn.y*tu.z-tn.z*tu.y,tn.z*tu.x-tn.x*tu.z,tn.x*tu.y-tn.y*tu.x};}
 double stem(double x,double y,double z)const{const double*s=&p[1];double u=y-60;x-=s[0]+s[2]*u;z-=s[1]+s[3]*u;double k=s[5]/s[4],zz=z/k;
  double d=(len(x,zz)-s[4]);{double g=len(x/s[4],zz/s[4]),g1=len(x/s[4],zz/(s[4]*k));if(g>1e-6)d*=g/std::max(g1,1e-6)/1.0;d=(len(x,zz)-s[4])*(g>1e-6?std::min(g/std::max(g1,1e-6),1.5):1);}
  double R=5,e=y-(s[6]);double bot=len(std::max(d+R,0.),std::max(e+R,0.))+std::min(std::max(d+R,e+R),0.)-R;double t=s[7]-y;return -smin(-bot,-t,26);}
 double head(double x,double y,double z)const{double d=1e9;for(int i=0;i<NE;i++){const double*e=&p[E0+i*10];double v=ell(mulT(r[i],x-e[0],y-e[1],z-e[2]),e[3],e[4],e[5]);d=i?smin(d,v,std::max(e[9],1.)):v;}
  if(!tip){double c=cn.x*x+cn.y*y+cn.z*z-p[CUT+2];d=-smin(-d,-c,std::max(p[CUT+3],1.));}return d;}
 double body(double x,double y,double z)const{return smin(stem(x,y,z),head(x,y,z),std::max(p[9],1.));}
 double cup(double x,double y,double z)const{const double*t=&p[TIP];x-=t[0];y-=t[1];z-=t[2];double s=x*tn.x+y*tn.y+z*tn.z,u=x*tu.x+y*tu.y+z*tu.z,v=x*tv.x+y*tv.y+z*tv.z;
  double q=len(u,v/t[9]),R=t[8],h=t[7]/2-R,r1=t[5]-R,r2=t[6]-R;double yy=s-t[7]/2;
  double k2x=r2-r1,k2y=2*h,cax=q-std::min(q,yy<0?r1:r2),cay=std::fabs(yy)-h;double f=((r2-q)*k2x+(h-yy)*k2y)/(k2x*k2x+k2y*k2y);f=std::clamp(f,0.,1.);
  double cbx=q-r2+k2x*f,cby=yy-h+k2y*f;double sg=(cbx<0&&cay<0)?-1:1;return sg*std::sqrt(std::min(cax*cax+cay*cay,cbx*cbx+cby*cby))-R;}
 double all(double x,double y,double z)const{double d=body(x,y,z);return tip?std::min(d,cup(x,y,z)):d;}
};
// case: half width, half height, half depth, middle y, corner radius x, corner radius y up/down, exponents corner/depth, axis x, axis z, depth roundness, corner exponent
struct Box{V p;Box(const V&q):p(q){}
 double all(double x,double y,double z)const{x=std::fabs(x);y-=p[3];double ry=y<0?p[5]:p[6];double rx=p[4];double px=std::max(x-(p[0]-rx),0.)/rx,py=std::max(std::fabs(y)-(p[1]-ry),0.)/ry;double n=p[7];
  double g=std::pow(std::pow(px,n)+std::pow(py,n)+1e-30,1/n);double m=std::min(rx,ry);double d2;if(px>0||py>0)d2=(g-1)*m;else d2=std::max(x-(p[0]-rx),std::fabs(y)-(p[1]-ry))-m;
  double R=p[8],k=p[9];double a=std::max(d2+R,0.)/R,b=std::max(std::fabs(z)-(p[2]-p[10]),0.)/p[10];double h=std::pow(std::pow(a,k)+std::pow(b,k)+1e-30,1/k);
  if(a<=0&&b<=0)return -std::min(R,p[10]);return (h-1)*std::min(R,p[10]);}
};
static V load(const char*f){V v;FILE*i=fopen(f,"r");double x;while(i&&fscanf(i,"%lf",&x)==1)v.push_back(x);if(i)fclose(i);return v;}
static void save(const char*f,const V&v){FILE*o=fopen(f,"w");for(double x:v)fprintf(o,"%.5f\n",x);fclose(o);}
static std::vector<unsigned char> raw(const std::string&f){FILE*i=fopen(f.c_str(),"rb");std::vector<unsigned char>b(4064256);if(fread(b.data(),1,b.size(),i)!=b.size())exit(2);fclose(i);return b;}
