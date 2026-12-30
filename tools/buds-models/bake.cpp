#include "shade.h"
#include "max.h"
#include "smartcase.h"
#include <map>
#include <queue>
#include <array>
#include <algorithm>
// Turns the solids into small triangle meshes: position, slope, corner shade, part.
struct Vtx{P3 p,n;double ao;int part;double v=0;};
struct Mesh{std::vector<Vtx> v;std::vector<int> i;size_t solid=0;};
using F=std::function<double(double,double,double)>;using N=std::function<P3(P3)>;
static P3 grad(const F&f,P3 p,double h){return norm({f(p.x+h,p.y,p.z)-f(p.x-h,p.y,p.z),f(p.x,p.y+h,p.z)-f(p.x,p.y-h,p.z),f(p.x,p.y,p.z+h)-f(p.x,p.y,p.z-h)});}
static double shade(const F&f,P3 p,P3 n){double ao=1,w=1;for(double e:{3.,6.,11.,18.}){double g=f(p.x+n.x*e,p.y+n.y*e,p.z+n.z*e);ao-=std::max(0.,e-g)/e*.24*w;w*=.85;}return std::clamp(ao,.12,1.);}
// Surface nets, then each corner is pulled onto the surface.
static void nets(Mesh&m,const F&f,const F&all,const N&nor,P3 a,P3 b,double c,int part){int X=(b.x-a.x)/c+2,Y=(b.y-a.y)/c+2,Z=(b.z-a.z)/c+2;std::vector<float> g(X*Y*Z);{std::vector<std::thread> th;for(int w=0;w<8;w++)th.emplace_back([&,w]{for(int k=w;k<Z;k+=8)for(int j=0;j<Y;j++)for(int i=0;i<X;i++)g[(k*Y+j)*X+i]=f(a.x+i*c,a.y+j*c,a.z+k*c);});for(auto&t:th)t.join();}
 std::vector<int> id(X*Y*Z,-1);auto G=[&](int i,int j,int k){return g[(k*Y+j)*X+i];};
 for(int k=0;k+1<Z;k++)for(int j=0;j+1<Y;j++)for(int i=0;i+1<X;i++){double sx=0,sy=0,sz=0;int n=0;for(int e=0;e<12;e++){static const int A[12][6]={{0,0,0,1,0,0},{0,1,0,1,1,0},{0,0,1,1,0,1},{0,1,1,1,1,1},{0,0,0,0,1,0},{1,0,0,1,1,0},{0,0,1,0,1,1},{1,0,1,1,1,1},{0,0,0,0,0,1},{1,0,0,1,0,1},{0,1,0,0,1,1},{1,1,0,1,1,1}};auto*q=A[e];double u=G(i+q[0],j+q[1],k+q[2]),v=G(i+q[3],j+q[4],k+q[5]);if((u<0)==(v<0))continue;double t=u/(u-v);sx+=q[0]+(q[3]-q[0])*t;sy+=q[1]+(q[4]-q[1])*t;sz+=q[2]+(q[5]-q[2])*t;n++;}
   if(!n)continue;P3 p{a.x+(i+sx/n)*c,a.y+(j+sy/n)*c,a.z+(k+sz/n)*c};for(int s=0;s<3;s++){double d=f(p.x,p.y,p.z);P3 q=grad(f,p,.2);d=std::clamp(d,-c*.4,c*.4);p={p.x-q.x*d,p.y-q.y*d,p.z-q.z*d};}
   id[(k*Y+j)*X+i]=m.v.size();P3 nn=nor(p);m.v.push_back({p,nn,shade(all,p,nn),part});}
 auto quad=[&](int p,int q,int r,int s,bool flip){if(p<0||q<0||r<0||s<0)return;if(flip)std::swap(q,s);for(int t:{p,q,r,p,r,s})m.i.push_back(t);};auto I=[&](int i,int j,int k){return id[(k*Y+j)*X+i];};
 for(int k=1;k+1<Z;k++)for(int j=1;j+1<Y;j++)for(int i=1;i+1<X;i++){bool s=G(i,j,k)<0;if(s!=(G(i+1,j,k)<0))quad(I(i,j-1,k-1),I(i,j,k-1),I(i,j,k),I(i,j-1,k),!s);if(s!=(G(i,j+1,k)<0))quad(I(i-1,j,k-1),I(i-1,j,k),I(i,j,k),I(i,j,k-1),!s);if(s!=(G(i,j,k+1)<0))quad(I(i-1,j-1,k),I(i,j-1,k),I(i,j,k),I(i-1,j,k),!s);}}
static void tri(Mesh&m,int a,int b,int c){P3 A=m.v[a].p,B=m.v[b].p,C=m.v[c].p;P3 u{B.x-A.x,B.y-A.y,B.z-A.z},v{C.x-A.x,C.y-A.y,C.z-A.z},k{u.y*v.z-u.z*v.y,u.z*v.x-u.x*v.z,u.x*v.y-u.y*v.x};P3 n=m.v[a].n;if(k.x*n.x+k.y*n.y+k.z*n.z<0)std::swap(b,c);for(int t:{a,b,c})m.i.push_back(t);}
// A patch laid onto the surface as seen from one side. At angle a the view goes along (-sin a, 0, cos a).
static void patch(Mesh&m,const F&f,const N&nor,P3 mid,P3 dir,P3 U,P3 V,const std::vector<std::pair<double,double>>&edge,int part,double lift,double zmin){const int R=8,E=edge.size();int base=m.v.size();
 auto add=[&](double u,double v){P3 o{mid.x+U.x*u+V.x*v,mid.y+U.y*u+V.y*v,mid.z+U.z*u+V.z*v};double t=zmin+34;while(t>zmin-26&&f(o.x+dir.x*t,o.y+dir.y*t,o.z+dir.z*t)>0)t-=.1;P3 p{o.x+dir.x*t,o.y+dir.y*t,o.z+dir.z*t};P3 n=nor(p);m.v.push_back({{p.x+n.x*lift,p.y+n.y*lift,p.z+n.z*lift},n,1,part});};
 add(0,0);for(int r=1;r<=R;r++)for(auto&e:edge)add(e.first*r/R,e.second*r/R);for(int e=0;e<E;e++){int g=(e+1)%E;tri(m,base,base+1+e,base+1+g);for(int r=0;r+1<R;r++){int p=base+1+r*E;tri(m,p+e,p+E+e,p+E+g);tri(m,p+e,p+E+g,p+g);}}}
static std::vector<std::pair<double,double>> pill(double w,double h,double R,double rot,bool round){std::vector<std::pair<double,double>> o;const int n=72;for(int i=0;i<n;i++){double t;if(round)t=i*2*M_PI/n;else{/* even steps along the edge, so long shapes keep round ends */double a=w-2*R,b=h-2*R,q=M_PI/2*R,L=2*a+2*b+4*q,d=L*i/n,X=0,Y=0;const double cx[4]={w/2-R,-(w/2-R),-(w/2-R),w/2-R},cy[4]={h/2-R,h/2-R,-(h/2-R),-(h/2-R)};for(int k=0;k<4;k++){double g=(k%2?b:a);if(d<=q){double z=k*M_PI/2+d/R;X=cx[k]+R*cos(z);Y=cy[k]+R*sin(z);break;}d-=q;if(d<=g){double z=(k+1)*M_PI/2;X=cx[k]+R*cos(z);Y=cy[k]+R*sin(z);double f=g>0?d/g:0;X+=(cx[(k+1)%4]-cx[k])*f;Y+=(cy[(k+1)%4]-cy[k])*f;break;}d-=g;}t=atan2(Y,X);}double c=cos(t),s=sin(t);double lo=0,hi=std::max(w,h);for(int k=0;k<30;k++){double d=(lo+hi)/2,x=std::fabs(c*d),y=std::fabs(s*d);double g=round?len(x/w*2,y/h*2)-1:len(std::max(x-w/2+R,0.),std::max(y-h/2+R,0.))-R;(g<0?lo:hi)=d;}double u=c*lo,v=s*lo;o.push_back({u*cos(rot)-v*sin(rot),u*sin(rot)+v*cos(rot)});}return o;}
static void write(Mesh&m,const char*name,double cx,double cz){FILE*o=fopen((std::string("assets/")+name+".mesh").c_str(),"wb");int h[3]={(int)m.v.size(),(int)m.i.size(),(int)m.solid};if(m.v.size()>65535){puts("too big");exit(1);}fwrite(h,4,3,o);
 for(auto&v:m.v){short p[3]={(short)lround(v.p.x*64),(short)lround(v.p.y*64),(short)lround(v.p.z*64)};short n[3]={(short)lround(v.n.x*32767),(short)lround(v.n.y*32767),(short)lround(v.n.z*32767)};unsigned char a[2]={(unsigned char)lround(v.ao*255),(unsigned char)v.part};unsigned short w=lround(v.v*256);fwrite(p,2,3,o);fwrite(n,2,3,o);fwrite(a,1,2,o);fwrite(&w,2,1,o);}
 for(int i:m.i){unsigned short s=i;fwrite(&s,2,1,o);}fclose(o);printf("%s %zu corners, %zu triangles, %.0f KB\n",name,m.v.size(),m.i.size()/3,(12+m.v.size()*16+m.i.size()*2)/1024.);}
// Two parts that meet along g = 0: triangles across that line are cut there, so that the line is a clean one.
static void split(Mesh&m,const std::function<double(P3)>&g,int part,int only=-1){std::vector<double> d;for(auto&v:m.v)d.push_back(g(v.p));std::vector<int> i;std::map<std::pair<int,int>,int> cut;int n=m.v.size();
 for(int k=0;k<n;k++)if(only>=0&&m.v[k].part!=only)d[k]=1e9;else if(d[k]<0)m.v[k].part=part;
 auto at=[&](int a,int b){/* a: this side's corner */auto&id=cut[{a,b}];if(!id){Vtx p=m.v[a],q=m.v[b];double t=d[a]/(d[a]-d[b]);auto w=[&](double x,double y){return x+(y-x)*t;};p.p={w(p.p.x,q.p.x),w(p.p.y,q.p.y),w(p.p.z,q.p.z)};p.n=norm({w(p.n.x,q.n.x),w(p.n.y,q.n.y),w(p.n.z,q.n.z)});p.ao=w(p.ao,q.ao);id=m.v.size();m.v.push_back(p);}return id;};
 for(size_t t=0;t<m.i.size();t+=3){int a=m.i[t],b=m.i[t+1],c=m.i[t+2];bool A=d[a]<0,B=d[b]<0,C=d[c]<0;if((A==B&&B==C)||std::max({d[a],d[b],d[c]})>1e8){for(int k:{a,b,c})i.push_back(k);continue;}while(!((d[a]<0)!=(d[b]<0)&&(d[b]<0)==(d[c]<0))){int k=a;a=b;b=c;c=k;}int ab=at(a,b),ac=at(a,c),ba=at(b,a),ca=at(c,a);for(int k:{a,ab,ac,ba,b,c,ba,c,ca})i.push_back(k);}
 m.i=i;}
// Fewer corners where the surface is smooth: edges fold up as long as the surface stays where it was (quadric error).
static void thin(Mesh&m,double error,double longest){int n=m.v.size();using Q=std::array<double,10>;std::vector<Q> q(n,Q{});std::vector<std::vector<int>> at(n);std::vector<std::array<int,3>> t;std::vector<int> age(n,0);std::vector<char> gone(n,0);
 auto cross=[&](P3 a,P3 b,P3 c){P3 u{b.x-a.x,b.y-a.y,b.z-a.z},v{c.x-a.x,c.y-a.y,c.z-a.z};return P3{u.y*v.z-u.z*v.y,u.z*v.x-u.x*v.z,u.x*v.y-u.y*v.x};};auto dot=[](P3 a,P3 b){return a.x*b.x+a.y*b.y+a.z*b.z;};
 for(size_t i=0;i<m.i.size();i+=3){int a=m.i[i],b=m.i[i+1],c=m.i[i+2];if(a==b||b==c||a==c)continue;for(int k:{a,b,c})at[k].push_back(t.size());t.push_back({a,b,c});}
 for(int i=0;i<n;i++){P3 k=m.v[i].n;double d=-dot(k,m.v[i].p);double w[4]={k.x,k.y,k.z,d};int e=0;for(int a=0;a<4;a++)for(int b=a;b<4;b++)q[i][e++]+=w[a]*w[b];}
 auto cost=[&](const Q&k,P3 p){double w[4]={p.x,p.y,p.z,1},s=0;int e=0;for(int a=0;a<4;a++)for(int b=a;b<4;b++)s+=(a==b?1:2)*k[e++]*w[a]*w[b];return s;};
 struct E{double c;int a,b,x,y;bool operator<(const E&o)const{return c>o.c;}};std::priority_queue<E> heap;
 // Corner a goes to where b is.
 auto push=[&](int a,int b){P3 A=m.v[a].p,B=m.v[b].p;double l=len(len(A.x-B.x,A.y-B.y),A.z-B.z);if(l>longest||dot(m.v[a].n,m.v[b].n)<.98)return;double c=cost(q[a],B);if(c<error*error)heap.push({c+l*l*1e-7,a,b,age[a],age[b]});};
 for(auto&k:t)for(int i=0;i<3;i++){push(k[i],k[(i+1)%3]);push(k[(i+1)%3],k[i]);}
 while(!heap.empty()){E e=heap.top();heap.pop();if(gone[e.a]||gone[e.b]||age[e.a]!=e.x||age[e.b]!=e.y)continue;int a=e.a,b=e.b;P3 B=m.v[b].p;bool good=true;std::vector<int> ra,rb;
  for(int k:at[a])for(int c:t[k])if(c!=a)ra.push_back(c);for(int k:at[b])for(int c:t[k])if(c!=b)rb.push_back(c);for(auto*r:{&ra,&rb}){std::sort(r->begin(),r->end());r->erase(std::unique(r->begin(),r->end()),r->end());}
  std::vector<int> both;std::set_intersection(ra.begin(),ra.end(),rb.begin(),rb.end(),std::back_inserter(both));if(both.size()!=2)continue;
  for(int k:at[a]){auto&f=t[k];if(f[0]==b||f[1]==b||f[2]==b)continue;P3 p[3];for(int i=0;i<3;i++)p[i]=f[i]==a?B:m.v[f[i]].p;P3 was=cross(m.v[f[0]].p,m.v[f[1]].p,m.v[f[2]].p),is=cross(p[0],p[1],p[2]);double lw=std::sqrt(dot(was,was)),li=std::sqrt(dot(is,is)),longer=0;for(int i=0;i<3;i++){P3 d{p[i].x-p[(i+1)%3].x,p[i].y-p[(i+1)%3].y,p[i].z-p[(i+1)%3].z};longer=std::max(longer,dot(d,d));}bool off=false;for(int c:f)off|=dot(is,m.v[c==a?b:c].n)*(dot(was,m.v[c].n)<0?-1:1)<.8*li;if(off||dot(was,is)<.9*lw*li||li<.18*longer||longer>longest*longest*1.7){good=false;break;}}
  if(!good)continue;gone[a]=1;for(int k:at[a]){auto&f=t[k];if(f[0]==b||f[1]==b||f[2]==b){for(int c:f)if(c!=a){auto&l=at[c];l.erase(std::find(l.begin(),l.end(),k));}f={-1,-1,-1};}else{for(int&c:f)if(c==a)c=b;at[b].push_back(k);}}
  for(int i=0;i<10;i++)q[b][i]+=q[a][i];age[b]++;std::vector<int> ring;for(int k:at[b])for(int c:t[k])if(c!=b)ring.push_back(c);std::sort(ring.begin(),ring.end());ring.erase(std::unique(ring.begin(),ring.end()),ring.end());for(int c:ring){push(b,c);push(c,b);}}
 std::vector<int> to(n,-1);std::vector<Vtx> v;m.i.clear();for(auto&f:t)if(f[0]>=0)for(int c:f){if(to[c]<0){to[c]=v.size();v.push_back(m.v[c]);}m.i.push_back(to[c]);}m.v=v;}
static void decals(Mesh&m,const Scene&S,const F&f,const N&nor){m.solid=m.i.size();for(size_t q=0;q<S.D.size();q++){auto&d=S.D[q];int part=d.mat==LED?4:d.mat==METAL||d.mat==GROOVE?3:2;
  if(d.ang==999){P3 A{-82,-60,52},B{-52,-74,58},c{(A.x+B.x)/2,(A.y+B.y)/2,(A.z+B.z)/2};P3 n=nor(c);P3 u=norm({B.x-A.x,B.y-A.y,B.z-A.z});double k=u.x*n.x+u.y*n.y+u.z*n.z;u=norm({u.x-n.x*k,u.y-n.y*k,u.z-n.z*k});P3 v{n.y*u.z-n.z*u.y,n.z*u.x-n.x*u.z,n.x*u.y-n.y*u.x};patch(m,f,nor,c,n,v,u,pill(11,42,5.5,0,false),2,.35,0);continue;}
  double a=d.ang*M_PI/180,c=cos(a),s=sin(a),X=d.x-S.cx,Y=d.y-140;if(d.x==0){const double*p=&S.B.p[1];double u=Y-60;X=(p[0]+p[2]*u)*c+(p[1]+p[3]*u)*s;}
  double R=std::min(d.w,d.h)/2;if(d.mat==METAL&&S.kind==2)R=3.5;patch(m,f,nor,{X*c,Y,X*s},{-s,0,c},{c,0,s},{0,1,0},pill(d.w,d.h,R,d.rot*M_PI/180,S.kind==0&&d.ang==-30),part,.35,S.kind==2?60:S.dz[q]);}}
int main(){std::vector<std::thread> jobs;
 for(int k=0;k<2;k++)jobs.emplace_back([k]{Scene S(k,load(k?"t3.txt":"o3.txt"));Mesh m;F core=[&](double x,double y,double z){return S.core(x,y,z);},all=[&](double x,double y,double z){return S.bud(x,y,z);};N soft=[&](P3 q){double e=1.5;return norm({S.soft(q.x+e,q.y,q.z)-S.soft(q.x-e,q.y,q.z),S.soft(q.x,q.y+e,q.z)-S.soft(q.x,q.y-e,q.z),S.soft(q.x,q.y,q.z+e)-S.soft(q.x,q.y,q.z-e)});};
  nets(m,core,all,soft,{-128,-88,-45},{8,84,112},1.9,0);
  if(k){F cup=[&](double x,double y,double z){double c=S.B.cup(x,y,z);return -smin(-c,S.hole(x,y,z),3);};nets(m,cup,all,[&](P3 p){return grad(cup,p,.6);},{-90,-62,30},{8,34,125},1.9,1);}
  decals(m,S,core,soft);if(k){const double*t=&S.B.p[TIP];double s=t[7]-3.2;P3 n=S.B.tn,c{t[0]+n.x*s,t[1]+n.y*s,t[2]+n.z*s};int b=m.v.size();m.v.push_back({c,n,1,2});for(int i=0;i<40;i++){double a=i*M_PI/20,u=9.4*cos(a),v=12.6*sin(a);m.v.push_back({{c.x+S.B.tu.x*u+S.B.tv.x*v,c.y+S.B.tu.y*u+S.B.tv.y*v,c.z+S.B.tu.z*u+S.B.tv.z*v},n,1,2});}for(int i=0;i<40;i++)tri(m,b,b+1+i,b+1+(i+1)%40);}
  write(m,k?"earbud_tips":"earbud_open",0,0);});
 for(int k=0;k<2;k++)jobs.emplace_back([k]{Scene S(k?2:6,load(k?"ct.txt":"co.txt"));Mesh m;F f=[&](double x,double y,double z){return S.C.all(x,y,z);};N n=[&](P3 p){P3 g=grad(f,p,1.2);return norm({g.x+p.x/S.C.p[0]*.10,g.y+(p.y-S.C.p[3])/S.C.p[1]*.07,g.z});};nets(m,f,f,n,{-130,-100,-52},{130,102,52},3.6,0);decals(m,S,f,n);write(m,k?"case_tips":"case_open",0,0);});
 jobs.emplace_back([]{Max M(load("m.txt"));Mesh m;P3 a{-140,-22,-66},b{4,142,66};F sh=[&](double x,double y,double z){return M.shell(x,y,z);},pd=[&](double x,double y,double z){return M.pad(x,y,z);},rd=[&](double x,double y,double z){return M.rod(x,y,z);},all=[&](double x,double y,double z){return std::min(M.shell(x,y,z),M.pad(x,y,z));};
  nets(m,sh,all,[&](P3 p){return grad(sh,p,2);},a,b,2.7,5);nets(m,pd,all,[&](P3 p){return grad(pd,p,1.5);},a,b,2.7,6);// Across the cushion from the opening (0) over the face to the outer side: the knit follows it.
  for(auto&v:m.v)if(v.part==6){P3 l=M.loc(v.p.x,v.p.y,v.p.z);l.x-=M.p[14];l.y-=M.p[19];double t=atan2(l.y,l.z),c=fabs(cos(t)),s=fabs(sin(t)),o=1/pow(pow(c/M.p[15],2.6)+pow(s/M.p[16],2.6),1/2.6),i=1/len(c/(M.p[15]-25),s/(M.p[16]-26));double phi=atan2(l.x,len(l.y,l.z)-(o+i)/2);if(phi<-M_PI/2)phi+=2*M_PI;v.v=std::clamp((M_PI*1.5-phi)*14,0.,100.);}
  nets(m,rd,all,[&](P3 p){return grad(rd,p,.4);},{-120,-26,-8},{-104,22,8},1.3,3);
  // The headband, left half: an outline measured from the front, two rails that join into the arm, a net hanging between them.
  std::vector<std::pair<double,double>> O={{0,5.2},{20,7},{39,11},{57,19},{69.6,28},{79,36},{87,44},{93,52},{99.5,61},{105,69},{108.9,78},{112,86},{114.8,94},{117,102},{118.5,111},{119.6,119},{120.2,128},{120.4,132}};
  const int K=110;std::vector<double> L{0};for(size_t i=1;i<O.size();i++)L.push_back(L.back()+len(O[i].first-O[i-1].first,O[i].second-O[i-1].second));
  auto at=[&](double t){double s=std::clamp(t,0.,1.)*L.back();size_t i=1;while(i+1<L.size()&&L[i]<s)i++;double u=(s-L[i-1])/(L[i]-L[i-1]);return std::pair<double,double>{O[i-1].first+(O[i].first-O[i-1].first)*u,O[i-1].second+(O[i].second-O[i-1].second)*u};};
  auto smooth=[&](double t){double x=0,y=0,w=0;for(int d=-6;d<=6;d++){double q=t+d*.018,e=exp(-d*d/12.);std::pair<double,double> p;if(q<0){p=at(-q);p.first=-p.first;}else if(q>1){auto e1=at(1),e2=at(2-q);p={2*e1.first-e2.first,2*e1.second-e2.second};}else p=at(q);x+=p.first*e;y+=p.second*e;w+=e;}return std::pair<double,double>{x/w,y/w};};
  auto tab=[](std::vector<std::pair<double,double>> v,double y){if(y<=v[0].first)return v[0].second;for(size_t i=1;i<v.size();i++)if(y<v[i].first){double t=(y-v[i-1].first)/(v[i].first-v[i-1].first);t=t*t*(3-2*t)*.5+t*.5;return v[i-1].second+(v[i].second-v[i-1].second)*t;}return v.back().second;};
  struct St{P3 c,n,t;double r,w,sag;};std::vector<St> st;for(int i=0;i<=K;i++){double t=double(i)/K;auto p=smooth(t),q=smooth(t+.004),o=smooth(t-.004);double dx=q.first-o.first,dy=q.second-o.second,l=len(dx,dy);dx/=l;dy/=l;P3 in{dy,-dx,0};in={-(dy),dx,0};double y=p.second,r=tab({{50,4.8},{78,7.4}},y);St s;s.n={-in.x,in.y,0};s.t={-dx,dy,0};s.c={-p.first+s.n.x*r,p.second-140+s.n.y*r,0};s.r=r;s.w=tab({{46,25.5},{54,23},{62,18.5},{70,9.5},{80,0}},y);s.sag=tab({{5,20},{44,12},{61,6.5},{71,0}},y);st.push_back(s);}
  for(int o=0;o<5;o++){auto q=st;for(int i=1;i<K;i++){auto m=[&](double St::*f){return(q[i-1].*f+2*q[i].*f+q[i+1].*f)/4;};double r=m(&St::r);st[i].c.x+=st[i].n.x*(r-st[i].r);st[i].c.y+=st[i].n.y*(r-st[i].r);st[i].r=r;st[i].w=m(&St::w);st[i].sag=m(&St::sag);}}
  for(int side=-1;side<=1;side+=2){int b0=m.v.size();const int Q=16;for(auto&s:st)for(int e=0;e<Q;e++){double g=e*2*M_PI/Q;P3 n{-s.n.x*cos(g),-s.n.y*cos(g),sin(g)};m.v.push_back({{s.c.x+n.x*s.r,s.c.y+n.y*s.r,side*s.w+n.z*s.r},n,1,7});}for(int i=0;i<K;i++)for(int e=0;e<Q;e++){int p=b0+i*Q,g=(e+1)%Q;tri(m,p+e,p+Q+e,p+Q+g);tri(m,p+e,p+Q+g,p+g);}int c=m.v.size();P3 dn{0,1,0};m.v.push_back({{st[K].c.x,st[K].c.y,0},dn,1,7});for(int e=0;e<Q;e++){m.v.push_back({m.v[b0+K*Q+e].p,dn,1,7});}for(int e=0;e<Q;e++)tri(m,c,c+1+e,c+1+(e+1)%Q);}
  int last=0;while(last<K&&st[last].sag>.4)last++;for(int face=-1;face<=1;face+=2){int b0=m.v.size();const int Q=14;for(int i=0;i<=last;i++)for(int e=0;e<=Q;e++){auto&s=st[i];double u=2.*e/Q-1,d=s.sag*(1-u*u)+face*1.1,sl=s.w>1?2*s.sag*u/s.w:0;P3 n=norm({s.n.x*face,s.n.y*face,face*sl});m.v.push_back({{s.c.x+s.n.x*d,s.c.y+s.n.y*d,u*s.w},n,face>0?.92:.8,8,L.back()*i/K});}for(int i=0;i<last;i++)for(int e=0;e<Q;e++){int p=b0+i*(Q+1)+e;tri(m,p,p+Q+1,p+Q+2);tri(m,p,p+Q+2,p+1);}}
  m.solid=m.i.size();write(m,"headphones",0,0);
  // What only one of the two ear cups has, each a small mesh of its own (the right one mirrored like its cup). Places were read off
  // photos of the headphones lying in their case, so they are given there and turned back on the hinge (CaseScene).
  N slope=[&](P3 p){return grad(sh,p,2);};for(int right=0;right<2;right++){Mesh d;struct Spot{P3 p,n,u,w;};
   auto spot=[&](double x,double y,double z){const double S=sin(.4962),C=cos(.4962);double u=x+113,v=y-10,l=u*S+v*C,a=-z;P3 p{-113+l*S+a*C,17+l*C-a*S,-(u*C-v*S)};for(int k=0;k<60;k++){double e=sh(p.x,p.y,p.z);P3 g=grad(sh,p,.5);e=std::clamp(e,-2.,2.);p={p.x-g.x*e*.7,p.y-g.y*e*.7,p.z-g.z*e*.7};}
    // Across: towards the cushion. Along: around the cup.
    P3 n=slope(p),w{C,-S,0};double k=w.x*n.x+w.y*n.y+w.z*n.z;w=norm({w.x-n.x*k,w.y-n.y*k,w.z-n.z*k});return Spot{p,n,{n.y*w.z-n.z*w.y,n.z*w.x-n.x*w.z,n.x*w.y-n.y*w.x},w};};
   auto at=[&](const Spot&s,double u,double w,double h){return P3{s.p.x+s.u.x*u+s.w.x*w+s.n.x*h,s.p.y+s.u.y*u+s.w.y*w+s.n.y*h,s.p.z+s.u.z*u+s.w.z*w+s.n.z*h};};
   // A solid that stands out: its side, a round edge, its top. With grip its side has fine ribs.
   auto knob=[&](const Spot&s,const std::vector<std::pair<double,double>>&e,double h,double soft,int part,bool grip){int E=e.size();const int R=5;double half=0;for(auto&q:e)half=std::max(half,len(q.first,q.second));int b=d.v.size();
    for(int r=0;r<=R;r++)for(int i=0;i<E;i++){auto q=e[i],a=e[(i+E-1)%E],c=e[(i+1)%E];double nx=c.second-a.second,ny=a.first-c.first,l=len(nx,ny);nx/=l;ny/=l;if(nx*q.first+ny*q.second<0){nx=-nx;ny=-ny;}double t=r?(r-1)*M_PI/2/(R-1):0,in=soft*(1-cos(t)),up=r?h-soft+soft*sin(t):-3;P3 n{nx*cos(t),ny*cos(t),sin(t)};n=norm({s.u.x*n.x+s.w.x*n.y+s.n.x*n.z,s.u.y*n.x+s.w.y*n.y+s.n.y*n.z,s.u.z*n.x+s.w.z*n.y+s.n.z*n.z});d.v.push_back({at(s,q.first-nx*in,q.second-ny*in,up),n,grip&&r<2&&i%2?.45:1,part});}
    for(int r=0;r<R;r++)for(int i=0;i<E;i++){int g=(i+1)%E,x=b+r*E;tri(d,x+i,x+g,x+E+i);tri(d,x+g,x+E+g,x+E+i);}int c=d.v.size();d.v.push_back({at(s,0,0,h),s.n,1,part});for(int i=0;i<E;i++)tri(d,c,b+R*E+i,b+R*E+(i+1)%E);};
   auto dark=[&](const Spot&s,const std::vector<std::pair<double,double>>&e,int part=2,double lift=.35){patch(d,sh,slope,s.p,s.n,s.u,s.w,e,part,lift,-20);};
   if(right){knob(spot(-93,-7,-9),pill(12,12,6,0,true),4.2,1.1,5,true);knob(spot(-133,12,-9),pill(14,6.6,3.3,0,false),1.7,1,5,false);d.solid=d.i.size();
    dark(spot(-147,33,-9),pill(7,2.4,1.2,0,false));dark(spot(-49,134,-6),pill(15.4,6.6,3.3,0,false),3,.3);dark(spot(-49,134,-6),pill(13,4.4,2.2,0,false),2,.6);dark(spot(-60,134,-6),pill(1.8,1.8,.9,0,true));dark(spot(-49,134,-13),pill(5,2.6,1.3,0,false));}
   else dark(spot(-147,36,-9),pill(19,2.8,1.4,0,false));
   write(d,right?"headphones_right":"headphones_left",0,0);}});
 jobs.emplace_back([]{SmartCase K;F f=[&](double x,double y,double z){return K.body(x,y,z);},g=[&](double x,double y,double z){return K.flap(x,y,z);};N n=[&](P3 p){return grad(f,p,.5);},o=[&](P3 p){return grad(g,p,.8);};
  Mesh m;nets(m,f,f,n,{-168,-20,-68},{168,152,28},1.15,0);for(auto&v:m.v){for(int k=0;k<4;k++){double d=f(v.p.x,v.p.y,v.p.z);P3 q=grad(f,v.p,.3);v.p={v.p.x-q.x*d*.7,v.p.y-q.y*d*.7,v.p.z-q.z*d*.7};}v.n=n(v.p);}thin(m,.03,5);
  split(m,[&](P3 p){return K.room(p.x,p.y,p.z)-K.W*.3;},3);
  // Seams along the edges.
  auto seam=[&](Mesh&q,std::function<double(P3)> g,double from,double wide){split(q,[&](P3 p){return g(p)-from-wide;},9,0);split(q,[&](P3 p){return g(p)-from;},0,9);for(auto&v:q.v)if(v.part==9)v.part=1;};
  // The back goes on into the flap without one.
  auto brim=K.edgeline();seam(m,[&](P3 p){if(K.rim(p.x,p.y,p.z)>20)return 99.;double d=1e9;for(auto&e:brim)d=std::min(d,len(len(p.x-e.x,p.y-e.y),p.z-e.z));return d+(p.z<-44?std::max(100-std::fabs(p.x),0.):0);},4.5,1);seam(m,[&](P3 p){return p.y<102?99.:K.slot(p.x,p.y,p.z)+std::max(std::fabs(p.z+20)-35,0.)*.9;},3.5,1);
  m.solid=m.i.size();
  // The line around the rib on the back, and the fold along its middle.
  patch(m,[&](double x,double y,double z){return f(x,y,-40-z);},[&](P3 p){return P3{0,0,1};},{0,65,0},{0,0,1},{1,0,0},{0,1,0},pill(1.6,76,.8,0,false),2,0,0);
  for(size_t k=m.v.size()-1-8*72;k<m.v.size();k++){auto&v=m.v[k];v.p.z=-40-v.p.z;v.n=n(v.p);v.p.z-=.8;}for(size_t k=m.i.size()-3*72*15;k<m.i.size();k+=3)std::swap(m.i[k],m.i[k+1]);
  {auto A=pill(24,80,12,0,false),B=pill(22.4,78.4,11.2,0,false);int b=m.v.size(),E=A.size();for(auto*e:{&A,&B})for(auto&u:*e){double z=-90;while(z<-30&&f(u.first,65+u.second,z)>0)z+=.05;P3 p{u.first,65+u.second,z},q=n(p);m.v.push_back({{p.x+q.x*.8,p.y+q.y*.8,p.z+q.z*.8},q,1,2});}for(int e=0;e<E;e++){int g=(e+1)%E;tri(m,b+e,b+g,b+E+e);tri(m,b+g,b+E+g,b+E+e);}}
  write(m,"smart_case",0,0);
  // Its corners are only moved along with the bend, so it needs them close together there.
  Mesh q;nets(q,g,g,o,{-108.3,-165.4,-5.3},{108,14,5.5},1.1,0);thin(q,.05,4);split(q,[&](P3 p){double s=2.4*(1-K.soft((-p.y+8)/16));return 1.9-p.z+s;},3);seam(q,[&](P3 p){return p.y>-8?99:-K.sheet(p.x,-p.y);},4,1);q.solid=q.i.size();write(q,"smart_case_flap",0,0);});
 for(auto&j:jobs)j.join();}
