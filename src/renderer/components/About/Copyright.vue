<template>
  <el-row class="copyright">
    <el-col :span="10" class="copyright-left">
      <a target="_blank" rel="noopener noreferrer" :href="repositoryUrl">
        &copy;2026 OHtrix - MikannQAQ
      </a>
    </el-col>
    <el-col :span="14" class="copyright-right">
      <a target="_blank" rel="noopener noreferrer" :href="repositoryUrl">
        {{ $t('about.license') }}
      </a>
      <a target="_blank" rel="noopener noreferrer" :href="repositoryUrl">
        {{ $t('about.about') }}
      </a>
      <a target="_blank" rel="noopener noreferrer" :href="repositoryUrl">
        {{ $t('about.support') }}
      </a>
      <a target="_blank" rel="noopener noreferrer" :href="repositoryUrl">
        {{ $t('about.release') }}
      </a>
    </el-col>
  </el-row>
</template>

<script>
  export default {
    name: 'mo-copyright',
    data () {
      return {
        repositoryUrl: 'https://github.com/HanversionOvO/OHtrix'
      }
    }
  }
</script>

<style lang="scss">
.copyright {
  width: 100%;
  font-size: $--font-size-small;
  a {
    color: $--app-copyright-color;
    text-decoration: none;
  }
}
.copyright-left {
  text-align: left;
}

.copyright-right {
  text-align: right;
  a {
    margin-left: 20px;
  }
}
</style>
