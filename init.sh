#!/bin/bash
set -e


# Create non-template copies of all template files, unless already present

for templateFile in backend-config/*.template.*; do

  file=${templateFile/.template}	

  if [ ! -f "$file" ]; then cp "$templateFile" "$file"; fi
done	

for templateFile in certs/*.template.*; do

  file=${templateFile/.template}	

  if [ ! -f "$file" ]; then cp "$templateFile" "$file"; fi
done	


if [ ! -d nginx/sites-enabled ]; then mkdir nginx/sites-enabled; fi

for templateFile in nginx/sites-available/*.template.*; do

   name=${templateFile##*/}

   file=nginx/sites-enabled/${name/.template}

  if [ ! -f "$file" ]; then cp "$templateFile" "$file"; fi
done



# The proxy files for the client certificate check by Authup (see README)
if [ ! -d nginx/sites-enabled-authup ]; then mkdir nginx/sites-enabled-authup; fi

for templateFile in nginx/sites-available-authup/*.template.*; do

   name=${templateFile##*/}

   file=nginx/sites-enabled-authup/${name/.template}

  if [ ! -f "$file" ]; then cp "$templateFile" "$file"; fi
done

# The clients for the client certificate check by Authup (see README)
if [ ! -f authup/provisioning/site.yaml ]; then cp authup/site.template.yaml authup/provisioning/site.yaml; fi

if [ ! -f .env ]; then cp .env.template .env; fi

