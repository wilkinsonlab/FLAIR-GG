# Ruby 3.4. Ruby 3.2 reached end of life and its image carries far more
# unpatched OS packages. The old json-ld / json clash seen under 3.3 is gone
# with the gem versions in Gemfile.lock (json 2.19, json-ld 3.3): the test
# suite passes under 3.2 and 3.4 alike.
ARG RUBY_IMAGE=ruby:3.4-slim

# ---- Stage 1: compile the gems -------------------------------------------
# Compilers and -dev headers live only in this stage, so they never reach
# the final image (and never show up in its vulnerability scans).
FROM ${RUBY_IMAGE} AS gems

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        build-essential \
        pkg-config \
        libxml2-dev \
        libxslt1-dev \
        libyaml-dev \
        libraptor2-dev && \
    rm -rf /var/lib/apt/lists/*

WORKDIR /server/vp-interface

# Only the dependency manifests, so this layer and the install below are
# reused until the gems themselves change. The gemspec is deliberately left
# out: the Gemfile does not use it, and its version changes every release.
COPY Gemfile Gemfile.lock ./

RUN bundle config set --global build.nokogiri '--use-system-libraries' && \
    bundle install --jobs "$(nproc)" --retry 5 && \
    rm -rf /usr/local/bundle/cache

# ---- Stage 2: the runtime image ------------------------------------------
FROM ${RUBY_IMAGE}

ENV LANG=C.UTF-8 \
    LANGUAGE=C.UTF-8 \
    LC_ALL=C.UTF-8

# Shared libraries the compiled gems link against (no compilers or headers),
# plus any OS security fixes released since the base image was built.
RUN apt-get update && \
    apt-get upgrade -y --no-install-recommends && \
    apt-get install -y --no-install-recommends \
        libxml2 \
        libxslt1.1 \
        libyaml-0-2 \
        libraptor2-0 && \
    rm -rf /var/lib/apt/lists/*

# The installed gems and bundler config (BUNDLE_APP_CONFIG is /usr/local/bundle
# in the official Ruby images).
COPY --from=gems /usr/local/bundle /usr/local/bundle

WORKDIR /server/vp-interface

# Application code last: a code-only release rebuilds and ships just this layer.
COPY . .

EXPOSE 4567

CMD ["bundle", "exec", "ruby", "run.rb"]
