-- AI Chef: food cost on net price, allergen verification gate, illustrative images.
set local role authenticated;
select tests.login('00000000-0000-0000-0000-00000000a001');

insert into public.recipes (id, name, kind, portions, selling_price_gross, vat_rate) values
  ('70000000-0000-0000-0000-000000000001', 'Vodka Lemon', 'cocktail', 1, 11.00, 10);
insert into public.recipe_ingredients (recipe_id, product_id, quantity, unit) values
  ('70000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', 0.04, 'bt'),   -- 4 cl of a 12.50 € bottle
  ('70000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000002', 0.05, 'kg');   -- 50 g lemons at 2 €/kg

-- cost = 0.04*12.5 + 0.05*2 = 0.60; net price = 11 / 1.10 = 10.00; food cost = 6.00 %
select tests.eq((select cost_per_portion from public.bigi_recipe_cost('70000000-0000-0000-0000-000000000001')), 0.6000, 'cost per portion');
select tests.eq((select price_net from public.bigi_recipe_cost('70000000-0000-0000-0000-000000000001')), 10.0000, 'net price');
select tests.eq((select food_cost_pct from public.bigi_recipe_cost('70000000-0000-0000-0000-000000000001')), 6.00, 'food cost %');

-- Menu cannot be published until a human verified allergens; changing allergens invalidates the check.
insert into public.menu_versions (id, location_id, name) values
  ('71000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002', 'Fuori carta');
insert into public.menu_items (id, menu_version_id, recipe_id, name, price_gross) values
  ('72000000-0000-0000-0000-000000000001', '71000000-0000-0000-0000-000000000001', '70000000-0000-0000-0000-000000000001', 'Vodka Lemon', 11);
insert into public.menu_item_allergens (menu_item_id, allergen, source) values ('72000000-0000-0000-0000-000000000001', 'solfiti', 'ai_suggestion');
select tests.throws($$select public.bigi_publish_menu('71000000-0000-0000-0000-000000000001')$$, 'allergeni');
select public.bigi_verify_allergens('72000000-0000-0000-0000-000000000001');
insert into public.menu_item_allergens (menu_item_id, allergen) values ('72000000-0000-0000-0000-000000000001', 'sedano');
select tests.throws($$select public.bigi_publish_menu('71000000-0000-0000-0000-000000000001')$$, 'allergeni');
select public.bigi_verify_allergens('72000000-0000-0000-0000-000000000001');
select public.bigi_publish_menu('71000000-0000-0000-0000-000000000001');
select tests.eq((select status from public.menu_versions where id = '71000000-0000-0000-0000-000000000001'), 'published', 'menu published');

-- AI images must be labelled as illustrative
select tests.throws($$insert into public.recipe_images (recipe_id, storage_path, caption)
  values ('70000000-0000-0000-0000-000000000001', 'chef/x.png', 'Foto del piatto')$$, 'check');
reset role;
