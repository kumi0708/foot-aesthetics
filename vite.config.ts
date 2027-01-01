import { defineConfig } from 'vite';

// GitHub Pages のサブパスでも動くよう、資源は相対パスで参照する
export default defineConfig({ base: './', build: { target: 'es2022', chunkSizeWarningLimit: 900 } });
