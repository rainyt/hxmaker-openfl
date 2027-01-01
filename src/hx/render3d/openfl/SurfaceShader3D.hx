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
		#if defined(TEXTURED) || defined(UV0_AUX)
		attribute vec3 aUV;
		VARYING vec3 vUV;
		#endif
		#ifdef UV1
		attribute vec2 aUV1;
		VARYING vec2 vUV1;
		#endif
		#ifdef VERTEX_COLOR
		attribute vec4 aVertexColor;
		VARYING vec4 vVertexColor;
		#endif
		#ifndef DEPTH_PASS
		attribute vec3 aNormal;
		#ifndef BILLBOARD
		uniform mat4 uWorld;
		#endif
		VARYING vec3 vWorld;
		VARYING vec3 vNormal;
		#ifdef NORMAL_MAP
		attribute vec4 aTangent;
		VARYING vec4 vTangent;
		float transformHandedness(mat3 m) {
			return dot(m[0], cross(m[1], m[2])) < 0.0 ? -1.0 : 1.0;
		}
		#endif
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
			#endif
			#ifdef BILLBOARD
			#ifdef INSTANCED
			p = vec4(cardPosition(aVertex.xy, uWorld * instanceWorld), 1.0);
			#else
			p = vec4(cardPosition(aVertex.xy, uWorld), 1.0);
			#endif
			#elif defined(INSTANCED)
			p = instanceWorld * p;
			#endif
			gl_Position = uMVP * p;
			#if defined(TEXTURED) || defined(UV0_AUX)
			vUV = aUV;
			#endif
			#ifdef UV1
			vUV1 = aUV1;
			#endif
			#ifdef VERTEX_COLOR
			vVertexColor = aVertexColor;
			#endif
			#ifndef DEPTH_PASS
			#ifdef BILLBOARD
			vWorld = p.xyz;
			vNormal = cross(uCardRight, uCardUp);
			#else
			vWorld = (uWorld * p).xyz;
			#ifdef SKIN_COUNT
			vNormal = transformNormal(mat3(uWorld) * mat3(skin), aNormal);
			#elif defined(INSTANCED)
			vNormal = transformNormal(mat3(uWorld) * mat3(instanceWorld), aNormal);
			#else
			vNormal = transformNormal(mat3(uWorld), aNormal);
			#endif
			#endif
			#ifdef NORMAL_MAP
			#ifdef SKIN_COUNT
			mat3 tangentMatrix = mat3(uWorld) * mat3(skin);
			vTangent = vec4(tangentMatrix * aTangent.xyz, aTangent.w * transformHandedness(tangentMatrix));
			#elif defined(INSTANCED)
			mat3 tangentMatrix = mat3(uWorld) * mat3(instanceWorld);
			vTangent = vec4(tangentMatrix * aTangent.xyz, aTangent.w * transformHandedness(tangentMatrix));
			#else
			mat3 tangentMatrix = mat3(uWorld);
			vTangent = vec4(tangentMatrix * aTangent.xyz, aTangent.w * transformHandedness(tangentMatrix));
			#endif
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
		#if defined(TEXTURED) || defined(UV0_AUX)
		VARYING vec3 vUV;
		#endif
		#ifdef UV1
		VARYING vec2 vUV1;
		#endif
		#ifdef VERTEX_COLOR
		VARYING vec4 vVertexColor;
		#endif
		#ifdef CUSTOM_SHADER
		// 前 4 个槽位按旧签名传给 customSurface/customShade/customAlpha，其余供自定义代码直接读取。
		uniform vec4 uShaderParams[8];
		#endif
		#ifdef LIGHTMAP
		uniform sampler2D uLightmap;
		uniform vec4 uLightmapA;
		uniform vec4 uLightmapB;
		#endif
		#ifdef TOON
		uniform vec4 uToonA;
		uniform vec4 uToonB;
		uniform vec4 uToonLight;
		uniform vec4 uToonShadow;
		#endif
		#ifdef RIM
		uniform vec4 uRimA;
		uniform vec4 uRimColor;
		#endif
		#ifdef NORMAL_MAP
		VARYING vec4 vTangent;
		uniform sampler2D uNormalMap;
		uniform float uNormalScale;
		#endif
		#ifdef IBL
		uniform sampler2D uIblMap;
		uniform vec4 uIblA;
		uniform vec4 uIblB;
		uniform vec4 uProbeA;
		uniform vec4 uProbeB;
		#endif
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
			float field = mix(n.g, n.r, 0.70);
			float cover = clamp(uCloudShadowA.w, 0.0, 1.0);
			float mask = smoothstep(1.0 - cover, 1.0 - cover + 0.19, field);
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

		#ifdef TOON
		float toonBand(float value) {
			float bands = clamp(floor(uToonA.x + 0.5), 2.0, 4.0);
			float sum = 0.0;
			for (int i = 1; i <= 4; i++) {
				if (float(i) >= bands) break;
				float edge = uToonA.y + (1.0 - uToonA.y) * float(i - 1) / (bands - 1.0);
				sum += smoothstep(edge - uToonA.z, edge + uToonA.z, value) / (bands - 1.0);
			}
			return sum;
		}
		#endif

		#ifdef IBL
		vec3 iblRotate(vec3 dir) {
			return vec3(uIblA.z * dir.x - uIblA.w * dir.z, dir.y, uIblA.w * dir.x + uIblA.z * dir.z);
		}
		vec3 iblProbeDirection(vec3 dir) {
			vec3 ro = vWorld - uProbeA.xyz;
			vec3 ext = max(uProbeB.xyz, vec3(0.001));
			vec3 rd = vec3(abs(dir.x) < 0.0001 ? (dir.x < 0.0 ? -0.0001 : 0.0001) : dir.x,
				abs(dir.y) < 0.0001 ? (dir.y < 0.0 ? -0.0001 : 0.0001) : dir.y,
				abs(dir.z) < 0.0001 ? (dir.z < 0.0 ? -0.0001 : 0.0001) : dir.z);
			vec3 target = vec3(rd.x > 0.0 ? ext.x : -ext.x, rd.y > 0.0 ? ext.y : -ext.y, rd.z > 0.0 ? ext.z : -ext.z);
			vec3 t = (target - ro) / rd;
			float travel = max(min(t.x, min(t.y, t.z)), 0.05);
			return normalize(ro + dir * travel);
		}
		vec2 iblEquirect(vec3 dir) {
			float u = abs(dir.x) + abs(dir.z) < 0.00001 ? 0.5 : atan(dir.x, dir.z) * 0.15915494 + 0.5;
			return vec2(mix(uIblB.z, 1.0 - uIblB.z, u), 0.5 - asin(clamp(dir.y, -1.0, 1.0)) * 0.31830989);
		}
		#endif
		// CUSTOM_FUNCTIONS
		void main() {
			vec3 base = vColor.rgb;
			float alpha = vColor.a;
			float metal = vSurface.x;
			float rough = vSurface.y;
			vec3 emission = vEmission;
			float occlusion = 1.0;
			vec2 customUV = vec2(0.0);
			float vertexAlpha = 1.0;
			#ifdef TEXTURED
			#ifdef MULTI_TEXTURE
			if (vUV.z < 0.5) base *= texture2D(uTex0,vUV.xy).rgb;
			else if (vUV.z < 1.5) base *= texture2D(uTex1,vUV.xy).rgb;
			else if (vUV.z < 2.5) base *= texture2D(uTex2,vUV.xy).rgb;
			else base *= texture2D(uTex3,vUV.xy).rgb;
			#else
			#ifdef SURFACE_MAPS
			vec4 texel = uMap.x > 0.5 ? texture2D(uTexture,vUV.xy) : vec4(1.0);
			if (uMap.y > 0.5) {
				vec2 mr = texture2D(uMR,vUV.xy).bg;
				metal *= mr.x; rough *= mr.y;
			}
			if (uMap.z > 0.0) occlusion = mix(1.0,texture2D(uAO,vUV.xy).r,uMap.z);
			if (uMap.w > 0.5) {
				vec3 glow = texture2D(uGlow,vUV.xy).rgb;
				emission *= glow*glow;
			}
			#else
			vec4 texel = texture2D(uTexture,vUV.xy);
			#endif
			if (texel.a*uAlpha.z < uAlpha.y) discard;
			base *= texel.rgb;
			alpha *= mix(1.0,texel.a,uAlpha.x);
			#endif
			#endif
			#ifdef CUSTOM_SHADER
			#if defined(TEXTURED) || defined(UV0_AUX)
			customUV = vUV.xy;
			#endif
			#endif
			vec3 albedo = base*base;
			#ifdef VERTEX_COLOR
			albedo *= vVertexColor.rgb;
			vertexAlpha = vVertexColor.a;
			#endif
			vec3 ng = normalize(vNormal);
			vec3 v = normalize(uEnv[0].xyz - vWorld*(1.0-uEnv[0].w));
			if (dot(ng,v) < 0.0) ng = -ng;
			vec3 n = ng;
			#ifdef NORMAL_MAP
			vec3 tangentDir = vTangent.xyz;
			tangentDir = tangentDir - ng * dot(ng, tangentDir);
			float tangentLength = length(tangentDir);
			if (tangentLength > 0.0001) {
				tangentDir /= tangentLength;
				vec3 bitangentDir = cross(ng, tangentDir) * vTangent.w;
				vec3 mapN = texture2D(uNormalMap, vUV.xy).xyz * 2.0 - 1.0;
				mapN.xy *= uNormalScale;
				vec3 perturbed = tangentDir * mapN.x + bitangentDir * mapN.y + ng * mapN.z;
				if (dot(perturbed, perturbed) > 0.000001) n = normalize(perturbed);
			}
			#endif
			#ifdef CUSTOM_SURFACE
			customSurface(albedo, metal, rough, emission, vWorld, n, v, customUV, uShaderParams[0], uShaderParams[1], uShaderParams[2], uShaderParams[3]);
			#endif
			rough = clamp(rough,0.08,1.0);
			metal = clamp(metal,0.0,1.0);
			vec3 f0 = mix(vec3(0.04),albedo,metal);
			vec3 diffuse = albedo*(1.0-metal);
			#ifdef LIGHTMAP
			#ifdef UV1
			vec2 lmUV = vUV1;
			#else
			vec2 lmUV = vUV.xy;
			#endif
			vec4 lm = texture2D(uLightmap, lmUV * uLightmapA.xy + uLightmapA.zw);
			vec3 lightmapDiffuse = lm.rgb * lm.rgb * uLightmapB.x;
			#endif
			vec3 ambient = mix(uEnv[4].rgb,uEnv[3].rgb,n.y*0.5+0.5);
			vec3 reflected = mix(uEnv[4].rgb,uEnv[3].rgb,reflect(-v,n).y*0.5+0.5);
			vec3 indirectDiffuse = ambient * diffuse;
			vec3 indirectSpecular = reflected * f0 * (1.0 - 0.6 * rough);
			#ifdef IBL
			float iblWeight = 1.0;
			float probeEnabled = uProbeB.w;
			if (probeEnabled > 0.5) {
				vec3 q = abs((vWorld - uProbeA.xyz) / max(uProbeB.xyz, vec3(0.0001)));
				float edge = max(q.x, max(q.y, q.z));
				float blend = clamp(uProbeA.w, 0.001, 0.95);
				iblWeight = 1.0 - smoothstep(1.0 - blend, 1.0, edge);
			}
			if (iblWeight > 0.001 && vSurface.w > 0.5) {
				float inset = max(uIblB.y, 0.0001);
				vec3 iblDiffuse = vec3(0.0);
				if (uIblA.x > 0.0001) {
					vec2 duv = iblEquirect(iblRotate(n));
					iblDiffuse = texture2D(uIblMap, vec2(duv.x, mix(inset, 1.0 - inset, duv.y) * 0.2)).rgb * (uIblB.x * uIblA.x);
				}
				vec3 iblSpecular = vec3(0.0);
				if (uIblA.y > 0.0001) {
					vec3 reflectDir = reflect(-v, n);
					if (probeEnabled > 0.5) reflectDir = iblProbeDirection(reflectDir);
					vec2 ruv = iblEquirect(iblRotate(reflectDir));
					float roughPos = clamp((rough - 0.04) / 0.96, 0.0, 1.0) * 3.0;
					float band0 = floor(roughPos);
					float band1 = min(band0 + 1.0, 3.0);
					float bandMix = roughPos - band0;
					float rv = mix(inset, 1.0 - inset, ruv.y) * 0.2;
					vec3 spec0 = texture2D(uIblMap, vec2(ruv.x, (1.0 + band0) * 0.2 + rv)).rgb;
					vec3 spec1 = texture2D(uIblMap, vec2(ruv.x, (1.0 + band1) * 0.2 + rv)).rgb;
					vec3 Fibl = f0 + (max(vec3(1.0 - rough), f0) - f0) * pow(clamp(1.0 - dot(n, v), 0.0, 1.0), 5.0);
					iblSpecular = mix(spec0, spec1, bandMix) * (uIblB.x * uIblA.y) * Fibl;
				}
				indirectDiffuse = mix(indirectDiffuse, diffuse * iblDiffuse, iblWeight);
				indirectSpecular = mix(indirectSpecular, iblSpecular, iblWeight);
			}
			#endif
			#ifdef LIGHTMAP
			indirectDiffuse = mix(indirectDiffuse, lightmapDiffuse * diffuse, lm.a);
			#endif
			vec3 ambientLighting = (indirectDiffuse + indirectSpecular) * occlusion;
			vec3 c = ambientLighting;
			#ifdef TOON
			float toonVis = 1.0;
			#ifdef SHADOW
			toonVis *= visibility(max(dot(n,uEnv[1].xyz),0.0));
			#endif
			#ifdef CLOUD_SHADOW
			toonVis *= cloudShadowVisibility();
			#endif
			float toonLit = toonBand(max(dot(n,uEnv[1].xyz),0.0)) * toonVis;
			vec3 toonTint = mix(uToonShadow.rgb, uToonLight.rgb, toonLit);
			vec3 toonSun = uEnv[2].rgb;
			c += albedo * toonTint * toonSun * 0.42;
			vec3 toonH = v + uEnv[1].xyz;
			toonH *= inversesqrt(max(0.0001, dot(toonH, toonH)));
			float specCos = max(dot(n, toonH), 0.0);
			float toonSpec = smoothstep(uToonB.x - uToonA.z, uToonB.x + uToonA.z, specCos * specCos) * toonLit;
			c += uToonLight.rgb * (toonSpec * uToonA.w) * toonSun * 0.35;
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
					float localLit = toonBand(max(dot(n,l),0.0));
					c += albedo * uToonLight.rgb * localLit * color.rgb * fade * fade / (1.0 + dist2) * 0.42;
				}
			}
			#endif
			#else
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
			#endif
			#ifdef RIM
			float rimF = pow(clamp(1.0 - max(dot(n,v),0.0), 0.0, 1.0), max(uRimA.y, 0.5));
			c += uRimColor.rgb * (rimF * uRimA.x);
			#endif
			c = mix(albedo,c,vSurface.w) + emission;
			#ifdef CUSTOM_SHADE
			c = customShade(c, vWorld, n, v, customUV, albedo, uShaderParams[0], uShaderParams[1], uShaderParams[2], uShaderParams[3]);
			#endif
			float fog = clamp((length(uEnv[7].xyz-vWorld)-uEnv[3].w)*uEnv[4].w,0.0,1.0);
			c = mix(c,uEnv[5].rgb,fog)*uEnv[1].w;
			if (uEnv[2].w > 0.5) c = (c*(2.51*c+0.03))/(c*(2.43*c+0.59)+0.14);
			alpha *= vertexAlpha;
			#ifdef CUSTOM_ALPHA
			alpha *= clamp(customAlpha(c, vWorld, n, v, customUV, albedo, uShaderParams[0], uShaderParams[1], uShaderParams[2], uShaderParams[3]), 0.0, 1.0);
			#endif
			gl_FragColor = vec4(sqrt(clamp(c,0.0,1.0))*alpha, alpha);
		}";
}
