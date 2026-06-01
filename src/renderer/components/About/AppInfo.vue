<template>
  <div class="app-info">
    <div class="app-version">
      <a
        class="app-brand"
        target="_blank"
        rel="noopener noreferrer"
        href="https://github.com/HanversionOvO/OHtrix">
        <span class="app-brand-icon"></span>
        <span class="app-brand-name">OHtrix</span>
      </a>
      <span class="app-version-text">Version {{version}}</span>
    </div>
    <div class="app-icon"></div>
    <div class="engine-info" v-if="!!engine">
      <h4>{{ $t('about.engine-version') }} {{engine.version}}</h4>
      <ul v-if="!isMas()">
        <li
          v-for="(feature, index) in engine.enabledFeatures"
          v-bind:key="`feature-${index}`">
          {{ feature }}
        </li>
      </ul>
    </div>
  </div>
</template>

<script>
  import is from 'electron-is'

  export default {
    name: 'mo-app-info',
    props: {
      version: {
        type: String,
        default: ''
      },
      engine: {
        type: Object,
        default () {
          return {
            version: '',
            enabledFeatures: []
          }
        }
      }
    },
    methods: {
      isMas: is.mas
    }
  }
</script>

<style lang="scss">
.app-info {
  position: relative;
  margin: 8px 0;
  .app-brand {
    display: inline-flex;
    align-items: center;
    vertical-align: bottom;
    color: $--app-version-color;
    text-decoration: none;
    line-height: 24px;
  }
  .app-brand-icon {
    display: inline-block;
    width: 24px;
    height: 24px;
    margin-right: 8px;
    background: transparent url('~@/assets/app-icon.png') center center no-repeat;
    background-size: 24px 24px;
  }
  .app-brand-name {
    font-size: 22px;
    font-weight: 600;
  }
  .app-version-text {
    display: inline-block;
    vertical-align: bottom;
    font-size: $--font-size-large;
    margin-left: 20px;
    color: $--app-version-color;
    line-height: 18px;
  }
  .app-icon {
    position: absolute;
    top: 0;
    right: 0;
    background: transparent url('~@/assets/app-icon.png') center center no-repeat;
    background-size: 128px 128px;
    width: 128px;
    height: 128px;
  }
  .engine-info {
    margin: 50px 35% 0 8px;
    h4 {
      font-size: $--font-size-base;
      font-weight: normal;
      color: $--app-engine-title-color;
    }
    ul {
      font-size: 12px;
      color: $--app-engine-info-color;
      list-style: none;
      padding: 0;
      line-height: 20px;
      @include clearfix();
      li {
        float: left;
        width: 50%;
      }
    }
  }
}
</style>
