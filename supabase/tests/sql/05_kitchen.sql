-- KI-Koch: Food Cost auf Nettopreis, Allergenprüfungs-Schranke, illustrative Bilder.
set local role authenticated;
select tests.login('00000000-0000-0000-0000-00000000a001');

insert into public.recipes (id, name, kind, portions, selling_price_gross, vat_rate) values
  ('70000000-0000-0000-0000-000000000001', 'Vodka Lemon', 'cocktail', 1, 11.00, 10);
insert into public.recipe_ingredients (recipe_id, product_id, quantity, unit) values
  ('70000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', 0.04, 'bt'),   -- 4 cl einer Flasche zu 12,50 €
  ('70000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000002', 0.05, 'kg');   -- 50 g Zitronen zu 2 €/kg

-- Kosten = 0,04*12,5 + 0,05*2 = 0,60; Nettopreis = 11 / 1,10 = 10,00; Food Cost = 6,00 %
select tests.eq((select cost_per_portion from public.bigi_recipe_cost('70000000-0000-0000-0000-000000000001')), 0.6000, 'Kosten pro Portion');
select tests.eq((select price_net from public.bigi_recipe_cost('70000000-0000-0000-0000-000000000001')), 10.0000, 'Nettopreis');
select tests.eq((select food_cost_pct from public.bigi_recipe_cost('70000000-0000-0000-0000-000000000001')), 6.00, 'Food Cost %');

-- Speisekarte erst nach menschlicher Allergenprüfung veröffentlichbar; Änderungen an Allergenen heben die Prüfung auf.
insert into public.menu_versions (id, location_id, name) values
  ('71000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002', 'Tagesempfehlungen');
insert into public.menu_items (id, menu_version_id, recipe_id, name, price_gross) values
  ('72000000-0000-0000-0000-000000000001', '71000000-0000-0000-0000-000000000001', '70000000-0000-0000-0000-000000000001', 'Vodka Lemon', 11);
insert into public.menu_item_allergens (menu_item_id, allergen, source) values ('72000000-0000-0000-0000-000000000001', 'sulfite', 'ai_suggestion');
select tests.throws($$select public.bigi_publish_menu('71000000-0000-0000-0000-000000000001')$$, 'Allergenprüfung');
select public.bigi_verify_allergens('72000000-0000-0000-0000-000000000001');
insert into public.menu_item_allergens (menu_item_id, allergen) values ('72000000-0000-0000-0000-000000000001', 'sellerie');
select tests.throws($$select public.bigi_publish_menu('71000000-0000-0000-0000-000000000001')$$, 'Allergenprüfung');
select public.bigi_verify_allergens('72000000-0000-0000-0000-000000000001');
select public.bigi_publish_menu('71000000-0000-0000-0000-000000000001');
select tests.eq((select status from public.menu_versions where id = '71000000-0000-0000-0000-000000000001'), 'published', 'Speisekarte veröffentlicht');

-- KI-Bilder müssen als illustrativ gekennzeichnet sein
select tests.throws($$insert into public.recipe_images (recipe_id, storage_path, caption)
  values ('70000000-0000-0000-0000-000000000001', 'chef/x.png', 'Foto des Gerichts')$$, 'check');
reset role;
