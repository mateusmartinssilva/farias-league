// Os bits 8 a 13 da máscara identificam as seis câmeras locais.
// Câmeras comuns (inclusive replay) deixam todos esses bits ligados ou desligados.
uniform vec3 local_focus[6];
varying flat vec3 view_focus;

// Uma escolha por vértice, compartilhada por todos os fragmentos do triângulo.
// As camadas inferiores, inclusive as goleiras, podem mudar sem trocar de jogador.
vec3 camera_focus(uint layers, vec3 fallback) {
	uint id = (layers >> 8u) & 63u;
	if (id == 1u) { return local_focus[0]; }
	if (id == 2u) { return local_focus[1]; }
	if (id == 4u) { return local_focus[2]; }
	if (id == 8u) { return local_focus[3]; }
	if (id == 16u) { return local_focus[4]; }
	if (id == 32u) { return local_focus[5]; }
	return fallback;
}
