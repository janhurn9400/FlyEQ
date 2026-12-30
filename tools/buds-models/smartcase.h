#include "model.h"
// The soft case of the over-ear model, at its place around the ear cups lying flat (headphones' units: x right, y down, z to
// the viewer). Built from measures: a flat back, two pockets in front of it with upright walls and a gap between them, open at
// the top, and below each ear cup a band with a slot in front of it and one behind it. The flap is a sheet of its own, see `flap`.
struct SmartCase{using L=std::vector<std::pair<double,double>>;using L3=std::vector<P3>;static constexpr double Z=-20,H=38,W=4.6,BACK=Z-H+W+1;L o,front,back;
 static L curve(const L&c,bool ring,int k){L o;int n=c.size();for(int i=0;i+(ring?0:1)<n;i++)for(int s=0;s<k;s++){double t=s/double(k);auto at=[&](int j){return ring?c[(j+n)%n]:c[std::clamp(j,0,n-1)];};auto a=at(i-1),b=at(i),d=at(i+1),e=at(i+2);auto q=[&](double p,double q,double r,double w){return .5*(2*q+(r-p)*t+(2*p-5*q+4*r-w)*t*t+(3*q-p-3*r+w)*t*t*t);};o.push_back({q(a.first,b.first,d.first,e.first),q(a.second,b.second,d.second,e.second)});}if(!ring)o.push_back(c.back());return o;}
 SmartCase(){for(int e=0;e<3;e++)for(int k=0;k<96;k++){double w=k*M_PI/48,x=71+54*std::cos(w);eye[e].push_back({x,lip(x,e,w>M_PI)});}
  // The sides (they go on above the opening, so that front and back stay apart there), the lobes, the notch between them.
  L h={{161,-90},{164,-40},{166,0},{166,26},{163,46},{156.5,64},{148.5,78.5},{140.5,92.5},{131.5,107.5},{122.5,120},{111.5,131.6},{96,141.7},{78,146},{60,144},{42,137},{27,127.3},{14,116.5},{0,112}},c=h;for(int i=h.size()-2;i>=0;i--)c.push_back({-h[i].first,h[i].second});o=curve(c,true,6);
  // The upper edges as seen from the front, from the middle to the corner at the side: ever steeper towards it, so that they are round.
  front=round(curve({{0,3},{30,1.8},{60,-.8},{80,-2.6},{93,-2.4},{103,-.2},{112,3.2},{122,8.4},{132,15.7},{142,25},{152,39},{160,53},{166,64}},false,8),7);back=round(curve({{0,19},{60,19},{78,17},{87,10},{95,4},{106,1},{119,5.5},{133,15},{145,28},{155,43},{166,66}},false,8),2.5);
  plane.emplace_back(0,-100,190,172,[&](double x,double y){return outline(x,y);});for(int e=0;e<3;e++)plane.emplace_back(0,-80,190,40,[&](double x,double z){return hole(x,z,e);});}
 // Without the last small unevenness of a curve through points.
 static L round(const L&l,double wide){L o;for(int x=0;x<=180;x++){double a=0,b=0;for(int k=-24;k<=24;k++){double w=std::exp(-k*k/(2*wide*wide));a+=w*top(l,x+k);b+=w;}o.push_back({double(x),a/b});}return o;}
 static double top(const L&l,double x){x=std::fabs(x);for(size_t i=1;i<l.size();i++)if(x<=l[i].first){auto&a=l[i-1],&b=l[i];return a.second+(b.second-a.second)*(x-a.first)/std::max(b.first-a.first,1e-6);}return l.back().second+(x-l.back().first)*1.6;}
 // Distances in a plane, worked out once on a fine grid.
 struct Plane{double x0,y0;int w=0,h=0;std::vector<float> v;static constexpr double C=.5;
  template<class T>Plane(double a,double b,double c,double d,T f):x0(a),y0(b),w((c-a)/C+2),h((d-b)/C+2),v(w*h){for(int j=0;j<h;j++)for(int i=0;i<w;i++)v[j*w+i]=f(x0+i*C,y0+j*C);}
  double operator()(double x,double y)const{x=std::clamp((x-x0)/C,0.,w-1.001);y=std::clamp((y-y0)/C,0.,h-1.001);int i=x,j=y;x-=i;y-=j;const float*p=&v[j*w+i];return (p[0]*(1-x)+p[1]*x)*(1-y)+(p[w]*(1-x)+p[w+1]*x)*y;}};
 std::vector<Plane> plane;
 double flat(double x,double y)const{return plane[0](std::fabs(x),y);}
 double outline(double x,double y)const{double m=1e9;bool in=false;int n=o.size();for(int i=0,j=n-1;i<n;j=i++){double ax=o[j].first,ay=o[j].second,bx=o[i].first-ax,by=o[i].second-ay,px=x-ax,py=y-ay,t=std::clamp((px*bx+py*by)/(bx*bx+by*by+1e-9),0.,1.);m=std::min(m,len(px-bx*t,py-by*t));if((o[i].second>y)!=(ay>y)&&x<bx*(y-ay)/by+ax)in=!in;}return in?-m:m;}
 static double smax(double a,double b,double k){return -smin(-a,-b,k);}
 // Two half spaces that meet in a round edge.
 static double edge(double a,double b,double r){return len(std::max(a+r,0.),std::max(b+r,0.))+std::min(std::max(a,b)+r,0.)-r;}
 // Closed at the top, filled.
 double filled(double x,double y,double z)const{// The sides are almost half round, the rest is less so.
  // At the top the front leans back a little, below the flap.
  if(z>Z)z+=4*soft((16-y)/22)*soft((z-Z)/20);
  double ax=std::fabs(x),d=edge(flat(x,y),std::fabs(z-Z)-H,18+12*soft((ax-105)/38));
  // In front of the back: the round walls of the two pockets touch each other in the middle, and part below.
  double gap=edge(1.3-ax,z-(Z+H),22),wedge=((y-105)-ax)*.7;double low=std::clamp((y-12)/30,0.,1.);d=smax(d,std::min(smax(gap,wedge,5)-12*(1-low*low*(3-2*low)),z-BACK),8);
  // The rib on the back.
  if(z<Z-20){double r=std::clamp((12-len(x,std::max(std::fabs(y-65)-28,0.)))/4,0.,1.);d-=2*r*r*(3-2*r);}return d;}
 // Where the ear cups lie.
 double room(double x,double y,double z)const{return smax(filled(x,y,z)+W,std::min(8-std::fabs(x),y-44),5);}
 // A true distance near the surface, so that the corners of the mesh land on it.
 double body(double x,double y,double z)const{double d=raw(x,y,z),e=.5;if(std::fabs(d)>12)return d;return d/std::max(1.,len(len(raw(x+e,y,z)-d,raw(x,y+e,z)-d),raw(x,y,z+e)-d)/e);}
 double raw(double x,double y,double z)const{double s=std::max(filled(x,y,z),-room(x,y,z));
  // Open at the top, front and back each with an edge of their own.
  s=smax(s,-rim(x,y,z),5);
  return smax(s,-slot(x,y,z),4.5);}
 // From an edge of the opening downwards; front and back each have their own.
 double rim(double x,double y,double z)const{return (y-upper(x,z))*.8;}
 double upper(double x,double z)const{double f=soft((z-Z+8)/16);return top(back,x)*(1-f)+top(front,x)*f;}
 // Points along the edge, close together, and how far something on the outside is from it: the line beside it runs evenly around.
 L3 edgeline()const{L3 o;auto walk=[&](auto at){double a=0,b=60;for(int k=0;k<120&&at(a)>0;k++)a+=.5;if(at(a)>0)return -1.;b=a;a=std::max(a-.5,0.);for(int k=0;k<12;k++){double m=(a+b)/2;(at(m)>0?a:b)=m;}return a;};
  for(int side=-1;side<=1;side+=2){for(double x=0;x<150;x+=.4)for(int face=-1;face<=1;face+=2){double t=walk([&](double t){double z=Z+face*(50-t);return filled(x,upper(x,z),z);});if(t>=0)o.push_back({side*x,upper(x,Z+face*(50-t)),Z+face*(50-t)});}
   for(double z=Z-H;z<=Z+H;z+=.4){double t=walk([&](double t){return filled(175-t,upper(175-t,z),z);});if(t>=0)o.push_back({side*(175-t),upper(175-t,z),z});}}return o;}
 // The slots along the band, through which one sees the ear cups and their cushions: straight at the band, round at the
 // front and the back; the band dips down softly for the port. Their outlines as seen from below (0 front, 1 front with the
 // port, 2 back), and the true distance to them, so that edge and seam run evenly
 // around. They are 4 smaller all around than what is cut out, which makes the ends round.
 L eye[3];static double lip(double x,int e,bool low){double t=(std::fabs(x)-71)/54,h=std::sqrt(std::max(0.,1-t*t*t*t));if(e==2)return low?-41-3.5*h:-41;return low?-1-(e?10*soft((21-std::fabs(std::fabs(x)-46))/8):0):-1+5.5*h;}
 double slot(double x,double y,double z)const{if(y<90)return 99;return std::max(std::min(plane[x>0?2:1](std::fabs(x),z),plane[3](std::fabs(x),z)),98-y);}
 double hole(double x,double z,int e)const{x=std::fabs(x);double m=1e9;auto&l=eye[e];for(size_t i=0;i<l.size();i++){auto&a=l[i],&b=l[(i+1)%l.size()];double u=b.first-a.first,v=b.second-a.second,t=std::clamp(((x-a.first)*u+(z-a.second)*v)/(u*u+v*v+1e-9),0.,1.);m=std::min(m,len(x-a.first-u*t,z-a.second-v*t));}
  return (x>17&&x<125&&z<lip(x,e,false)&&z>lip(x,e,true)?-m:m)-4;}
 static double soft(double t){t=std::clamp(t,0.,1.);return t*t*(3-2*t);}
 // Lying flat: y = 0 at the back of the case, up to the front edge. The shader folds it. Wider at its base.
 static constexpr double LONG=159.1;
 // It sweeps out to the back of the case.
 static double wide(double u){return 78+28*std::pow(std::clamp(1-u/52,0.,1.),1.3);}
 static double sheet(double x,double u){const double r=28,a=std::fabs(x)-wide(u)+r,b=u-LONG+r;return len(std::max(a,0.),std::max(b,0.))+std::min(std::max(a,b),0.)-r;}
 double flap(double x,double y,double z)const{/* its base sinks into the back, so that the two look like one piece */z-=2.4*(1-soft((-y+8)/16));double u=-y,w=wide(u),r=28,a=std::fabs(x)-w+r,b=std::max(u-LONG,-u-8)+r;if(u<LONG/2){b=-u-8;return smax(std::max(a-r,b),std::fabs(z)-2.2,2);}
  return smax(len(std::max(a,0.),std::max(b,0.))+std::min(std::max(a,b),0.)-r,std::fabs(z)-2.2,2);}};
