package hx.render3d.openfl;

/** 光照和阴影共用骨骼与顶点输入。只为实际使用的路径编译着色器。 */
class SurfaceShader3D {
	public static inline var VERTEX:String = "
		#ifdef GL_ES
		#define VARYING varying mediump
		#else
		#define VARYING varying
		#endif
		attribute vec4 aVertex;
		uniform mat4 uMVP;
		#ifdef SKIN_COUNT
		attribute vec4 aJoints;
		attribute vec4 aWeights;
		uniform mat4 uSkin[SKIN_COUNT];
		#endif
		#ifdef TEXTURED
		attribute vec3 aUV;
		VARYING vec3 vUV;
		#endif
		#ifndef DEPTH_PASS
		attribute vec3 aNormal;
		uniform mat4 uWorld;
		VARYING vec3 vWorld;
		VARYING vec3 vNormal;
		VARYING vec4 vColor;
		VARYING vec4 vSurface;
		VARYING vec3 vEmission;
		#ifdef MULTI_TEXTURE
		uniform vec4 uTint[4];
		uniform vec4 uSurface[4];
		uniform vec4 uEmission[4];
		#else
		uniform vec4 uColor;
		uniform vec4 uSurface;
		uniform vec4 uEmission;
		#endif
		#ifdef SHADOW
		uniform mat4 uLightVP;
		VARYING vec3 vShadow;
		#endif
		vec3 transformNormal(mat3 m, vec3 n) {
			vec3 a = cross(m[1], m[2]);
			vec3 r = a*n.x + cross(m[2], m[0])*n.y + cross(m[0], m[1])*n.z;
			return normalize(dot(a,m[0]) < 0.0 ? -r : r);
		}
		#endif
		void main() {
			vec4 p = vec4(aVertex.xyz,1.0);
			#ifdef SKIN_COUNT
			mat4 skin = uSkin[int(aJoints.x)] * aWeights.x + uSkin[int(aJoints.y)] * aWeights.y
			          + uSkin[int(aJoints.z)] * aWeights.z + uSkin[int(aJoints.w)] * aWeights.w;
			p = skin * p;
			#endif
			#ifdef INSTANCED
			mat4 instanceWorld = instanceMatrix();
			p = instanceWorld * p;
			#endif
			gl_Position = uMVP * p;
			#ifdef TEXTURED
			vUV = aUV;
			#endif
			#ifndef DEPTH_PASS
			vWorld = (uWorld * p).xyz;
			#ifdef SKIN_COUNT
			vNormal = transformNormal(mat3(uWorld) * mat3(skin), aNormal);
			#elif defined(INSTANCED)
			vNormal = transformNormal(mat3(uWorld) * mat3(instanceWorld), aNormal);
			#else
			vNormal = transformNormal(mat3(uWorld), aNormal);
			#endif
			#ifdef SHADOW
			vShadow = (uLightVP * vec4(vWorld,1.0)).xyz * 0.5 + 0.5;
			#endif
			#ifdef MULTI_TEXTURE
			int slot = int(aUV.z);
			vColor = vec4(uTint[slot].rgb,1.0);
			vSurface = uSurface[slot];
			vEmission = uEmission[slot].rgb;
			#else
			vColor = uColor;
			#ifdef INSTANCED
			vColor.rgb *= aInstanceColor;
			#endif
			vSurface = uSurface;
			vEmission = uEmission.rgb;
			#endif
			#endif
		}";

	public static inline var DEPTH:String = "
		#ifdef GL_ES
		#ifdef GL_FRAGMENT_PRECISION_HIGH
		precision highp float;
		#else
		precision mediump float;
		#endif
		#endif
		#ifdef TEXTURED
		#ifdef GL_ES
		varying mediump vec3 vUV;
		#else
		varying vec3 vUV;
		#endif
		uniform sampler2D uTexture;
		uniform vec3 uAlpha;
		#endif
		void main() {
			#ifdef TEXTURED
			if (texture2D(uTexture,vUV.xy).a * uAlpha.z < uAlpha.y) discard;
			#endif
			float d = gl_FragCoord.z * 255.0;
			gl_FragColor = vec4(floor(d)/255.0, fract(d), 0.0, 1.0);
		}";

	public static inline var FRAGMENT:String = "
		#ifdef GL_ES
		#ifdef GL_FRAGMENT_PRECISION_HIGH
		precision highp float;
		#else
		precision mediump float;
		#endif
		#define VARYING varying mediump
		#else
		#define VARYING varying
		#endif
		VARYING vec3 vWorld;
		VARYING vec3 vNormal;
		VARYING vec4 vColor;
		VARYING vec4 vSurface;
		VARYING vec3 vEmission;
		uniform vec4 uEnv[8];
		#ifdef CLOUD_SHADOW
		uniform sampler2D uCloudNoise;
		uniform vec4 uCloudShadowA;
		uniform vec4 uCloudShadowB;
		#endif
		#ifdef LOCAL_LIGHTS
		uniform vec4 uLocal[9];
		#endif
		#ifdef TEXTURED
		VARYING vec3 vUV;
		#ifdef MULTI_TEXTURE
		uniform sampler2D uTex0;
		uniform sampler2D uTex1;
		uniform sampler2D uTex2;
		uniform sampler2D uTex3;
		#else
		uniform sampler2D uTexture;
		uniform vec3 uAlpha;
		#ifdef SURFACE_MAPS
		uniform sampler2D uMR;
		uniform sampler2D uAO;
		uniform sampler2D uGlow;
		uniform vec4 uMap;
		#endif
		#endif
		#endif
		#ifdef CLOUD_SHADOW
		float cloudShadowVisibility() {
			vec3 sunDir = uEnv[1].xyz;
			if (sunDir.y <= 0.02) return 1.0;
			float thick = max(uCloudShadowA.y, 0.001);
			float topY = uCloudShadowA.x + thick;
			float targetY = uCloudShadowA.x + thick * 0.45;
			float aboveFade = 1.0 - smoothstep(targetY, topY, vWorld.y);
			if (aboveFade <= 0.001) return 1.0;
			float sampleY = min(topY, max(targetY, vWorld.y + thick * 0.25));
			float sunStep = max(sunDir.y, 0.02);
			float dy = sampleY - vWorld.y;
			if (dy <= 0.0 || dy > 1800.0 * sunStep) return 1.0;
			float proj = dy / sunStep;
			float farFade = 1.0 - smoothstep(1100.0, 1800.0, proj);
			if (farFade <= 0.001) return 1.0;
			vec3 p = vWorld + sunDir * proj;
			vec2 wind = fract(uCloudShadowB.yz);
			vec2 uv = fract(p.xz * uCloudShadowA.z + wind);
			vec4 n = texture2D(uCloudNoise, uv);
			float field = n.r * 0.55 + n.g * 0.25 + n.a * 0.20;
			float cover = clamp(uCloudShadowA.w, 0.0, 1.0);
			float mask = smoothstep(1.0 - cover, 1.0 - cover + 0.28, field);
			float density = clamp(uCloudShadowB.x, 0.0, 4.0);
			float strength = clamp(uCloudShadowB.w, 0.0, 1.0);
			float fade = smoothstep(0.02, 0.12, sunDir.y);
			return 1.0 - clamp(mask * density * strength * fade * farFade * aboveFade * 0.85, 0.0, 0.80);
		}
		#endif
		#ifdef SHADOW
		VARYING vec3 vShadow;
		uniform sampler2D uDepth;
		float compareDepth(vec2 uv,float z) {
			return step(z,dot(texture2D(uDepth,uv).rg,vec2(1.0,1.0/255.0)));
		}
		float visibility(float nl) {
			if (vSurface.z < 0.5 || any(lessThan(vShadow,vec3(0.0))) || any(greaterThan(vShadow,vec3(1.0)))) return 1.0;
			float z = vShadow.z - uEnv[6].x * (2.0 - nl);
			float lit;
			if (uEnv[6].z > 0.5) {
				vec2 o = vec2(0.5,-0.5) * uEnv[6].w;
				lit = (compareDepth(vShadow.xy+o.xx,z)+compareDepth(vShadow.xy+o.xy,z)
					+ compareDepth(vShadow.xy+o.yx,z)+compareDepth(vShadow.xy+o.yy,z))*0.25;
			} else lit = compareDepth(vShadow.xy,z);
			return mix(1.0,lit,uEnv[6].y);
		}
		#endif
		vec3 brdf(vec3 n,vec3 v,vec3 l,vec3 diffuse,vec3 f0,float rough) {
			float nl = max(dot(n,l),0.0);
			if (nl <= 0.0) return vec3(0.0);
			vec3 h = normalize(v+l);
			float nv = max(dot(n,v),0.001);
			float nh = max(dot(n,h),0.0);
			float vh = clamp(dot(v,h),0.0,1.0);
			float a = rough * rough;
			float aa = a*a;
			float d = nh*nh*(aa-1.0)+1.0;
			float distribution = aa / max(3.141593*d*d,0.000001);
			float k = (rough+1.0)*(rough+1.0)*0.125;
			float vis = 0.25 / (mix(nv,1.0,k)*mix(nl,1.0,k));
			vec3 f = f0 + (1.0-f0) * pow(1.0-vh,5.0);
			return ((1.0-f)*diffuse*0.31831 + f*distribution*vis)*nl;
		}
		void main() {
			vec3 base = vColor.rgb;
			float alpha = vColor.a;
			float metal = vSurface.x;
			float rough = vSurface.y;
			vec3 emission = vEmission;
			float occlusion = 1.0;
			#ifdef TEXTURED
			#ifdef MULTI_TEXTURE
			if (vUV.z < 0.5) base *= texture2D(uTex0,vUV.xy).rgb;
			else if (vUV.z < 1.5) base *= texture2D(uTex1,vUV.xy).rgb;
			else if (vUV.z < 2.5) base *= texture2D(uTex2,vUV.xy).rgb;
			else base *= texture2D(uTex3,vUV.xy).rgb;
			#else
			vec4 texel = texture2D(uTexture,vUV.xy);
			#ifdef SURFACE_MAPS
			if (uMap.x < 0.5) texel = vec4(1.0);
			if (uMap.y > 0.5) {
				vec2 mr = texture2D(uMR,vUV.xy).bg;
				metal *= mr.x; rough *= mr.y;
			}
			if (uMap.z > 0.0) occlusion = mix(1.0,texture2D(uAO,vUV.xy).r,uMap.z);
			if (uMap.w > 0.5) {
				vec3 glow = texture2D(uGlow,vUV.xy).rgb;
				emission *= glow*glow;
			}
			#endif
			if (texel.a*uAlpha.z < uAlpha.y) discard;
			base *= texel.rgb;
			alpha *= mix(1.0,texel.a,uAlpha.x);
			#endif
			#endif
			vec3 albedo = base*base;
			vec3 n = normalize(vNormal);
			vec3 v = normalize(uEnv[0].xyz - vWorld*(1.0-uEnv[0].w));
			if (dot(n,v) < 0.0) n = -n;
			rough = clamp(rough,0.08,1.0);
			metal = clamp(metal,0.0,1.0);
			vec3 f0 = mix(vec3(0.04),albedo,metal);
			vec3 diffuse = albedo*(1.0-metal);
			vec3 ambient = mix(uEnv[4].rgb,uEnv[3].rgb,n.y*0.5+0.5);
			vec3 reflected = mix(uEnv[4].rgb,uEnv[3].rgb,reflect(-v,n).y*0.5+0.5);
			vec3 c = (ambient*diffuse + reflected*f0*(1.0-0.6*rough))*occlusion;
			vec3 sun = uEnv[2].rgb;
			#ifdef SHADOW
			sun *= visibility(max(dot(n,uEnv[1].xyz),0.0));
			#endif
			#ifdef CLOUD_SHADOW
			sun *= cloudShadowVisibility();
			#endif
			c += brdf(n,v,uEnv[1].xyz,diffuse,f0,rough)*sun;
			#ifdef LOCAL_LIGHTS
			for (int i=0;i<3;i++) {
				if (float(i) >= uEnv[5].w) break;
				vec4 point = uLocal[i*3];
				vec4 color = uLocal[i*3+1];
				vec4 cone = uLocal[i*3+2];
				vec3 delta = point.xyz-vWorld;
				float dist2 = max(dot(delta,delta),0.0001);
				float fade = max(0.0,1.0-dist2*point.w);
				if (fade > 0.0) {
					vec3 l = delta * inversesqrt(dist2);
					if (cone.w > -1.5) fade *= smoothstep(cone.w,color.w,dot(-l,cone.xyz));
					c += brdf(n,v,l,diffuse,f0,rough)*color.rgb*fade*fade/(1.0+dist2);
				}
			}
			#endif
			c = mix(albedo,c,vSurface.w) + emission;
			float fog = clamp((length(uEnv[7].xyz-vWorld)-uEnv[3].w)*uEnv[4].w,0.0,1.0);
			c = mix(c,uEnv[5].rgb,fog)*uEnv[1].w;
			if (uEnv[2].w > 0.5) c = (c*(2.51*c+0.03))/(c*(2.43*c+0.59)+0.14);
			gl_FragColor = vec4(sqrt(clamp(c,0.0,1.0))*alpha, alpha);
		}";
}
