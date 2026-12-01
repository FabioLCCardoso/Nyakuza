shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 ink : source_color = vec4(0.12,0.85,1.0,1.0);
uniform float phase : hint_range(0.0,1.0) = 0.0;
uniform float power = 1.0;
void fragment(){
	float head = min(1.12, phase * 3.4);
	float tail = max(-0.12, phase * 1.65 - 0.55);
	float mask = smoothstep(tail-0.08,tail,UV.x)*(1.0-smoothstep(head-0.05,head,UV.x));
	float width = pow(max(0.0,sin(PI*UV.x)),0.65);
	float edge = abs(UV.y*2.0-1.0) / max(width,0.001);
	float bristle = 0.06*sin(UV.x*72.0)+0.035*sin(UV.x*153.0+UV.y*7.0);
	ALBEDO = mix(vec3(1.0), ink.rgb, smoothstep(0.12,0.65,edge));
	ALPHA = mask * (1.0-smoothstep(0.72,1.0,edge+bristle)) * power;
}
