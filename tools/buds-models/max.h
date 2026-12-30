#include "model.h"
// Left ear cup of the over-ear model: shell and cushion are rounded squircles in a tilted frame, the rod a short bar.
// 0 axis, 1-3 middle, 4-6 angles, 7 half depth, 8 half length, 9 half thickness, 10 corner, 11 corner exponent, 12 rim, 13 rim exponent,
// 14 cushion offset, 15,16 its halves, 17 half thickness, 18 corner, 19 slide along, 20 rod x, 21 rod radius, 22 turn
struct Max{V p;Rot r;Box A,C;static V bx(double a,double b,double t,double c,double n,double R,double k){return{a,b,t,0,std::min(c,a-1),std::min(c,b-1),std::min(c,b-1),n,R,k,t,0,0};}
 Max(const V&q):p(q),r(rot(q[4],q[5],q[6])),A(bx(q[7],q[8],q[9],q[10],q[11],q[12],q[13])),C(bx(q[15],q[16],q[17],q[18],q[11],q[17],2)){}
 P3 loc(double x,double y,double z)const{return mulT(r,x-p[1],y-p[2],z-p[3]);}
 double shell(double x,double y,double z)const{P3 l=loc(x,y,z);return A.all(l.z,l.y,l.x);}
 double pad(double x,double y,double z)const{P3 l=loc(x,y,z);l.x-=p[14];l.y-=p[19];double d=C.all(l.z,l.y,l.x);double h=ell({l.z,l.y,l.x-p[17]},p[15]-25,p[16]-26,p[17]*1.6);return -smin(-d,h,7);}
 double rod(double x,double y,double z)const{x-=p[20];double t=std::clamp(y,-16.,16.);return len(x,y-t,z)-p[21];}
 double all(double x,double y,double z)const{return std::min(std::min(shell(x,y,z),C.all(loc(x,y,z).z,loc(x,y,z).y-p[19],loc(x,y,z).x-p[14])),rod(x,y,z));}};
